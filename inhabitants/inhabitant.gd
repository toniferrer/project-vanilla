extends Node2D

signal walked(world_position: Vector2, duration: float)
signal walked_batch(start: Vector2, stride: Vector2, steps: int, step_delta: float)
signal rent_due
signal food_subsidy_paid(amount: int)
signal shift_completed(workplace: Polygon2D)
signal departed
signal indoor_building_changed(building: Polygon2D)

# Este script delega el cálculo de rutas en resident_routes.gd.
const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const Currency := preload("res://world/economy/currency.gd")
const ServiceQueue := preload("res://buildings/service_queue.gd")
const CriminalProfile := preload("res://crime/criminal_profile.gd")
const MAP_GROUP := &"map_inhabitants"
const MAX_INITIAL_AGE := 67
const MEN_NAMES: Array[String] = [
	"Alejandro", "Álvaro", "Andrés", "Daniel", "Diego", "Hugo", "Javier", "José",
	"Manuel", "Mateo", "Miguel", "Pablo", "Raúl", "Sergio", "Víctor",
]
const WOMEN_NAMES: Array[String] = [
	"Adriana", "Alba", "Ana", "Beatriz", "Carmen", "Clara", "Elena", "Inés", "Isabel",
	"Laura", "Lucía", "María", "Nuria", "Paula", "Sara", "Sofía", "Teresa",
]
const SURNAMES := [
	"Alonso", "Álvarez", "Castro", "Delgado", "Díaz", "Fernández", "García", "Gil",
	"Gómez", "González", "Hernández", "Jiménez", "López", "Martín", "Martínez",
	"Morales", "Moreno", "Muñoz", "Navarro", "Ortega", "Pérez", "Ramírez",
	"Romero", "Ruiz", "Sánchez", "Serrano", "Torres", "Vargas",
]
const RADIUS := 3.0  # Radio de ocupación en píxeles del mapa.
const PEDESTRIAN_BLOCK_LIMIT := 6.0
const PEDESTRIAN_OVERLAP_DURATION := 10.0
const DEPARTURE_BLOCK_LIMIT := 20.0
const ACCESS_SPACING_DELAY := 0.25
const PEDESTRIAN_SPACING_DELAY := 0.6
const PEDESTRIAN_REPLAN_DELAY := 6.0
const PEDESTRIAN_REPLAN_COOLDOWN := 4.0
const PEDESTRIAN_YIELD_DELAY := 1.0
const RELAXED_SPACING_FACTOR := 0.5
const PEDESTRIAN_DETOUR_DELAY := 0.25
const DOOR_YIELD_DISTANCE := 9.0
const DOOR_ARRIVAL_RADIUS := RADIUS * 2.0
const TRAM_APPROACH_DISTANCE := 32.0
const TRAM_ARRIVAL_RADIUS := RADIUS * 2.0 + 2.0
const LANE_OFFSET_STEP := 3.0
const LANE_OFFSET_COUNT := 3
const DOOR_SLOT_REACHED_DISTANCE := 0.5
const UNWALKABLE_RECOVERY_DISTANCE := 48.0  # Alcance máximo del rescate de peatones atorados.
const WALK_PREFERENCE := 25  # De 1 a 50. Cuanto más alto, más favorece caminar.
const TRAM_PREFERENCE := 30  # De 1 a 50. Cuanto más alto, más favorece el tranvía.
const VISIT_DURATION := 5  # Segundos de visita a un vecino.
const JOB_SEARCH_START_HOUR := 7.0
const WORK_DURATION := 80.0
const POLICE_SHIFT_COUNT := 3
const WORK_SHIFT_MINUTES := 480
const MINUTES_PER_DAY := 1440
const WEEKDAYS := ["Lunes", "Martes", "Miércoles", "Jueves", "Viernes", "Sábado", "Domingo"]
const MINUTES_PER_SECOND := WORK_SHIFT_MINUTES / WORK_DURATION
const JOB_REVIEW_INTERVAL_DAYS := 7
const WORK_ROUTE_NIGHT_MINUTES := 360
const NEIGHBOR_VISIT_PERCENT := 30  # Probabilidad diaria, de 0 a 100.
const LEISURE_DECAY_PER_HOUR := 1.0
const LEISURE_GAIN_PER_HOUR := 20.0
const LEISURE_SEEK_THRESHOLD := 80.0
const ENERGY_DECAY_PER_HOUR := 4.0
const ENERGY_GAIN_PER_HOUR := 10.0
const ENERGY_SEEK_THRESHOLD := 30.0
const LEGACY_SLEEP_DURATION := 80.0  # Solo para migrar partidas anteriores.
const BASE_WAGE := 5 * Currency.UNIT
const FOOD_PRICE := Currency.UNIT
const FOOD_PURCHASE_UNITS := 15
const FOOD_RESTOCK_THRESHOLD := 10
const GOVERNOR_RESTOCK_THRESHOLD := 4
const LEGACY_DEPARTURE_DAYS_WITHOUT_FOOD := 3
const PURCHASE_DURATION := 5.0
const SERVICE_RETRY_DELAY := 2.0
const HOME_SERVICE_RETRY_MIN := 4.0
const HOME_SERVICE_RETRY_SPREAD := 2.0

enum Sex { MAN, WOMAN }
enum Origin { UNKNOWN, NATIVE, OUTSIDE }
enum Movement { EXITING, TRAVELING, ENTERING, PARKING, WAITING_FOR_TRAM, RIDING_TRAM }
enum Activity { WORK, RENT_HOME, FREE_TIME, BUY_FOOD, VISIT_NEIGHBOR, RETURN_HOME, SLEEP_HOME, REST_HOME, LEGACY_STROLL = 8, PARK = 9 }
const ROUTE_ACTIVITY_NAMES := ["trabajo", "alquiler", "ocio", "compra", "visita vecinal",
	"vuelta a casa", "dormir", "descanso", "paseo", "parque"]
enum NeighborVisitDecision { PENDING, SKIP, VISIT }

static var _identity_rng := RandomNumberGenerator.new()
static var _save_id_generator := Crypto.new()
static var _park_rng := RandomNumberGenerator.new()
static var _hour_generation := 0
static var unwalkable_recoveries := 0  # Rescates acumulados desde que se cargó la partida.

var save_id := _save_id_generator.generate_random_bytes(16).hex_encode()
var is_governor := false
var governor_house: Callable
var buy_governor_food: Callable
var governor_food_errand := false
var governor_food_cargo := 0
var age := _identity_rng.randi_range(0, MAX_INITIAL_AGE)
var health := 100
var age_limit_day := 0
var home_slot := -1
var criminal_profile: CriminalProfile
var crime_wellbeing_loss := 0.0
var last_crime_impact_day := 0
var _security_destination := Vector2.INF
var _funeral_trip := false
var _security_path := PackedVector2Array()
var _security_waypoint := 0
var _security_revision := -1
var _security_routes: Routes
var _prison_confined := false:
	set(confined):
		_prison_confined = confined
		_sync_indoor_building()
var sex := _identity_rng.randi_range(Sex.MAN, Sex.WOMAN) as Sex
var origin := Origin.UNKNOWN
var full_name := _random_full_name()

# El generador asigna el color, el sistema de rutas y el cuadrado de origen.
var color := Color.RED
var routes: Routes:
	set(value):
		if routes != null:
			routes.pedestrian_view.remove(self)
		_visual_index_cell = Rect2()
		_lane_geometry_revision = -1
		routes = value
		if is_inside_tree() and is_node_ready():
			_sync_pedestrian_view()
var home_building: Polygon2D  # Cuadrado al que vuelve tras cada visita.
var parking_offset_y := 0.0
var transport_preferences := Routes.TransportPreferences.new(WALK_PREFERENCE, TRAM_PREFERENCE)
var current_hour: Callable
var pollution_at: Callable
var _hour_cache_generation := -1
var _hour_cache_value := 0.0
var indexed_price: Callable
var food_subsidy_per_unit: Callable
var defer_walking: Callable
var _schedule_movement: Callable
var _movement_processing := true
var schedule_wait: Callable
var cancel_wait: Callable
var remaining_wait: Callable
var _deferred_visit: Routes.Visit
var _resumed_physics_frame := -1
var _lane_geometry_revision := -1
var _lane_geometry_start := Vector2.INF
var _lane_geometry_target := Vector2.INF
var _lane_adjusted_target := Vector2.INF
var city_exit: Vector2
var city_door := Vector2.INF
const CityLaws := preload("res://laws/city_laws.gd")
var minimum_working_age := CityLaws.DEFAULT_WORKING_AGE
var retirement_age := CityLaws.NO_RETIREMENT_AGE
var work_bans := 0
const ADULT_AGE := 18
const MAX_FAMILY_SIZE := 4

class Family extends RefCounted:
	signal balance_changed
	signal food_stock_changed

	var save_id := Crypto.new().generate_random_bytes(16).hex_encode()
	var food_stock := 0:
		set(units):
			if food_stock != units:
				food_stock = units
				food_stock_changed.emit()
	var shopper_id := 0

	var balance := 0:
		set(amount):
			if amount != balance:
				balance = amount
				balance_changed.emit()

var family: Family
var _balance_before_joining_family := 0
var money: int:
	get:
		return family.balance if family != null else _balance_before_joining_family
	set(amount):
		if family != null:
			family.balance = amount
		else:
			_balance_before_joining_family = amount

var _visit: Routes.Visit  # Cuadrado de destino y puntos del camino.
var _activity := Activity.WORK
var _arrival_activity := Activity.WORK
var _day := 0
var _birth_day := 0
var _trip_day := 0
var rest_weekdays: Array[int] = []
var rest_job_changed := false
var rest_skip_day := 0
var rest_pay_end := -1
var rest_pay_workplace: Polygon2D
var rest_pay_fallback := 0
var rest_pay_kind := -1
var weekly_rest_count: Callable

var _work_shift := -1
var _legacy_police_shift := false
var _legacy_business_commute := false
var _ate_today := false
var _leaving_city := false
var _crossing_border := false
var _afforded_rent_today: Variant = null
var _afforded_transport_today := true
var _worked_today := false
var _workplace: Polygon2D
var _last_job_review_day := 0
var _work_route_warmup_day := -1
var _work_route_warmup_revision := -1
var _work_route_warmup_network := -1
var _work_commute: Routes.Visit
var _commute_revision := -1
var _commute_network_revision := -1
var _visited_neighbor_today := false
var _neighbor_visit_decision := NeighborVisitDecision.PENDING
var leisure := 100.0
var energy := 100.0
var _park_module: Polygon2D = null
var _park_offset := Vector2.ZERO
var _park_arrival_day := 0
var _pending_park_position := Vector2.INF
var _movement := Movement.EXITING:
	set(next_movement):
		if _movement == next_movement:
			return
		if _movement == Movement.RIDING_TRAM and next_movement != Movement.RIDING_TRAM:
			_release_tram_seat()
		if _movement == Movement.WAITING_FOR_TRAM:
			_release_tram_wait()
			if next_movement != Movement.RIDING_TRAM:
				show()
		_movement = next_movement
		if _movement == Movement.WAITING_FOR_TRAM:
			_release_tram_access()
			_release_door_access()
			_visit.tram.add_waiting_passenger(_visit.boarding_stop, _visit.alighting_stop,
					get_instance_id(), visual_appearance(), _tram_queue_ticket)
			_tram_queue_ticket = -1
			hide()
		_sync_indoor_building()
var _door_building: Polygon2D:
	set(building):
		_door_building = building
		_sync_indoor_building()
var _indoor_building_id := 0
var _service: ServiceQueue
var _tram: Routes.TramLine
var _last_boarded_line := 0
var _prepaid_line := 0
var _alighting_stop := 0
var _door_slot := -1
var _door_slot_building: Polygon2D
var _door_slot_reached := false
var _exit_reservation := Vector2.INF
var _exit_slot_attempt := 0
var _exit_slot_retry_frame := -1
var _tram_access_line: Routes.TramLine
var _tram_queue_ticket := -1
var _lane_offset := 0.0
var _lane_initialized := false
var _lane_geometry_check := false
var _walk_segment_start := Vector2.INF
var _blocked_target := Vector2.INF
var _blocked_distance := INF
var _blocked_time := 0.0
var _blocked_this_step := false
var _replan_cooldown := 0.0
var _departure_progress_position := Vector2.INF
var _departure_blocked_time := 0.0
var _detour_side := 0.0
var _detour_point := Vector2.INF
var _waypoint := 0:  # Índice del siguiente punto del camino.
	set(value):
		_waypoint = value
		_walk_segment_start = Vector2.INF
		_reset_pedestrian_detour()
var _route_revision := -1  # Versión del mapa con la que se calculó la ruta.
var _wait_remaining := 0.0
var _service_retry_remaining := 0.0
var _last_service_retry_frame := -2
var _sleeping := false
var _waiting_at_home := false
var _exiting_tree := false
var _inbound := false
var _visual_previous := Vector2.ZERO
var _visual_current := Vector2.ZERO
var _visual_tick := -1
var _visual_facing := 0
var _visual_index_cell := Rect2()


func _enter_tree() -> void:
	_exiting_tree = false
	if _schedule_movement.is_valid():
		_schedule_movement.call(self, _movement_processing)
	_snap_visual_position()
	_sync_pedestrian_view()
	_sync_indoor_building()


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	add_to_group(MAP_GROUP)
	set_notify_local_transform(true)
	if home_building != null:
		settle_at_home()

	_snap_visual_position()
	_sync_pedestrian()
	_sync_pedestrian_view()
	_sync_indoor_building()


func _notification(what: int) -> void:
	if not is_node_ready() or not is_inside_tree():
		return
	if what == NOTIFICATION_RESET_PHYSICS_INTERPOLATION:
		_snap_visual_position()
		_sync_pedestrian_view()
		if routes != null and is_visible_in_tree():
			routes.pedestrian_view.revision += 1
	elif what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED:
		_track_visual_position()
		if not Engine.is_in_physics_frame() and routes != null and is_visible_in_tree():
			routes.pedestrian_view.revision += 1
		_sync_pedestrian()
		if not _visual_index_cell.has_point(_visual_current):
			_sync_pedestrian_view()
	elif what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_pedestrian()
		_sync_pedestrian_view()
		_sync_indoor_building()


func _sync_pedestrian_view() -> void:
	if routes == null or _exiting_tree:
		return
	if is_visible_in_tree():
		_visual_index_cell = routes.pedestrian_view.update(self, _visual_previous, _visual_current)
	else:
		routes.pedestrian_view.remove(self)
		_visual_index_cell = Rect2()


func _snap_visual_position() -> void:
	_visual_current = global_position
	_visual_previous = _visual_current
	_visual_tick = -1


# Los índices del lote cambian al entrar o salir de pantalla. Se interpola la posición de cada habitante.
func _track_visual_position() -> void:
	if not Engine.is_in_physics_frame():
		_snap_visual_position()
		return
	var tick := Engine.get_physics_frames()
	if tick != _visual_tick:
		_visual_previous = _visual_current
		_visual_tick = tick
	_visual_current = global_position
	var movement := _visual_current - _visual_previous
	if movement == Vector2.ZERO:
		return
	if absf(movement.x) >= absf(movement.y):
		_visual_facing = 0 if movement.x > 0.0 else 2
	else:
		_visual_facing = 1 if movement.y > 0.0 else 3


func visual_facing(tick: int) -> int:
	# Las filas 0–3 siguen los ejes +X, +Y, −X y −Y del mapa.
	if _visual_tick == tick and _visual_current != _visual_previous:
		return _visual_facing
	return _visual_facing + 4


func visual_positions(tick: int) -> Vector4:
	var current := _visual_current if _visual_tick == tick else global_position
	var previous := _visual_previous if _visual_tick == tick else current
	return Vector4(previous.x, previous.y, current.x, current.y)


func visual_position(tick: int, fraction: float) -> Vector2:
	if _visual_tick == tick:
		return _visual_previous.lerp(_visual_current, fraction)
	return global_position


func _sync_pedestrian() -> void:
	if routes != null:
		var reserved := _exit_reservation.is_finite()
		var occupies_space := (is_visible_in_tree() or reserved) and _tram == null and not _crossing_border
		var point := _exit_reservation if reserved else global_position
		var priority := _blocked_time + (Routes.DOOR_EXIT_PRIORITY if reserved else 0.0)
		routes.update_pedestrian(get_instance_id(), point if occupies_space else Vector2.INF, priority)


func settle_at_home() -> void:
	_release_door_access()
	_release_tram_access()
	_door_building = home_building
	global_position = home_building.global_position
	reset_physics_interpolation()
	hide()


func resettle_at_home(new_module: Polygon2D = null) -> void:
	var workplace := _workplace
	var was_waiting_at_home := _waiting_at_home or _activity == Activity.REST_HOME
	_clear_park_state()
	_cancel_route_request()
	_release_service()
	_release_tram_seat()
	_movement = Movement.EXITING
	_visit = null
	_route_revision = -1
	_clear_service_wait()
	if new_module != null:
		reparent(new_module)
		_set_workplace(workplace)
	settle_at_home()
	if _sleeping or was_waiting_at_home:
		_waiting_at_home = was_waiting_at_home and not _sleeping
		_refresh_home_wake()
	else:
		_schedule_timed_wait()


func leave_displaced_home() -> void:
	_leave_city()


func join_family(new_family: Family) -> void:
	family = new_family
	family.balance += _balance_before_joining_family
	_balance_before_joining_family = 0


func start_inbound(city_routes: Routes, entrance: Polygon2D, trip: Routes.Visit = null) -> void:
	routes = city_routes
	_inbound = true
	_door_building = entrance
	_arrival_activity = Activity.RETURN_HOME
	_movement = Movement.TRAVELING
	if trip != null:
		# Cada miembro cambia su trayecto al bajar del tranvía.
		_visit = trip.copy_route()
		_route_revision = routes.revision


func start_border_arrival() -> void:
	_crossing_border = true
	global_position = city_door
	_sync_pedestrian()


func migration_prepaid_line() -> int:
	return _prepaid_line


func restore_migration_prepaid_line(line: int) -> void:
	_prepaid_line = line


func update_inbound_entrance(entrance: Polygon2D) -> void:
	if _door_building != entrance:
		_cancel_route_request()
		_door_building = entrance
		_route_revision = -1
		if _visit != null:
			_visit.building = entrance


func advance_inbound(delta: float) -> bool:
	if _crossing_border:
		if _walk_border_segment(city_exit, delta):
			_crossing_border = false
			_sync_pedestrian()
		return false
	var arrived := _advance_migration(Routes.access_point(_door_building), _door_building, delta)
	_finish_pedestrian_step(delta)
	if not arrived:
		return false
	_release_door_access()
	_release_tram_access()
	_inbound = false
	_visit = null
	_route_revision = -1
	_prepaid_line = 0
	_movement = Movement.EXITING
	return true


func wait_for_arriving_family() -> void:
	_release_door_access()
	_release_tram_access()
	_inbound = true
	hide()


func finish_inbound() -> void:
	_inbound = false


func has_completed_full_day() -> bool:
	return _day > _birth_day


func needs_met(free_rent: bool) -> int:
	var rent_covered: bool = free_rent if _afforded_rent_today == null else _afforded_rent_today
	return int(_ate_today) + int(rent_covered) + int(_afforded_transport_today)


func record_rent_payment(affordable: bool) -> void:
	_afforded_rent_today = affordable


func can_work() -> bool:
	return not is_governor and is_working_age() and not is_work_banned()


func is_working_age() -> bool:
	return age >= minimum_working_age and not is_retired()


func is_work_banned() -> bool:
	var ban := CityLaws.WORK_BAN_WOMAN if sex == Sex.WOMAN else CityLaws.WORK_BAN_MAN
	return (work_bans & ban) != 0


func is_retired() -> bool:
	return retirement_age != CityLaws.NO_RETIREMENT_AGE and age >= retirement_age


func has_job() -> bool:
	return is_instance_valid(_workplace)


func has_eaten_today() -> bool:
	return _ate_today


func is_sleeping() -> bool:
	return _sleeping


func duty_workplace() -> Polygon2D:
	if _arrival_activity == Activity.WORK and _service != null and _saved_wait_remaining(_wait_remaining) > 0.0:
		if _work_shift < 0:
			return _workplace
		var elapsed := _work_shift_elapsed()
		if _door_building == _workplace and elapsed >= 0.0 and elapsed < WORK_SHIFT_MINUTES:
			return _workplace
	return null


func is_inside_building(building: Polygon2D) -> bool:
	return not _prison_confined and _door_building == building and not visible and _movement != Movement.RIDING_TRAM


func current_inside_building() -> Polygon2D:
	return _door_building if _door_building != null and is_inside_building(_door_building) else null


func _sync_indoor_building() -> void:
	if not is_inside_tree() or _exiting_tree:
		return
	var building := current_inside_building()
	var id := building.get_instance_id() if is_instance_valid(building) else 0
	if id != _indoor_building_id:
		_indoor_building_id = id
		indoor_building_changed.emit(building if id != 0 else null)


func is_in_prison() -> bool:
	return _prison_confined


func is_assigned_to(building: Polygon2D) -> bool:
	return _workplace == building


func has_funeral_trip() -> bool:
	return _funeral_trip


func begin_funeral_trip(destination: Vector2, path: PackedVector2Array) -> void:
	_funeral_trip = true
	start_security_trip(destination, path, true)


func finish_funeral_trip(returned: bool) -> void:
	if not _funeral_trip:
		return
	_funeral_trip = false
	end_security_trip()
	if _service == null:
		return
	if returned:
		hide()
		_movement = Movement.EXITING
	if _wait_remaining <= 0.0:
		_complete_service()
	else:
		_schedule_timed_wait()


func is_available_for_security_trip() -> bool:
	return not _inbound and not _prison_confined and not is_leaving_city() \
		and not _funeral_trip and not is_queued_for_deletion() and _movement != Movement.RIDING_TRAM


func security_trip_origin() -> Vector2:
	if not visible or _movement in [Movement.EXITING, Movement.ENTERING]:
		return Routes.access_point(_door_building)
	return global_position


func start_security_trip(destination: Vector2, path: PackedVector2Array, keep_shift := false,
		planner: Routes = null) -> void:
	if _activity == Activity.PARK:
		# Abandona el parque para atender el viaje de seguridad.
		_clear_park_state()
		_activity = Activity.RETURN_HOME
		_arrival_activity = Activity.RETURN_HOME
	_waiting_at_home = false
	if cancel_wait.is_valid():
		_wait_remaining = _saved_wait_remaining(_wait_remaining)
		cancel_wait.call(self)
	_cancel_route_request()
	_release_tram_wait()
	if not keep_shift:
		_release_service()
		_wait_remaining = 0.0
	_sleeping = false
	_visit = null
	_route_revision = -1
	_movement = Movement.EXITING if security_trip_origin() != global_position else Movement.TRAVELING
	_security_destination = destination
	_security_path = path
	_security_waypoint = 0
	_security_routes = routes if planner == null else planner
	_security_revision = _security_routes.revision
	_set_movement_processing(true)


func security_destination() -> Vector2:
	return _security_destination


func come_out_for_execution(destination: Vector2) -> void:
	if not _security_destination.is_equal_approx(destination):
		start_security_trip(destination, PackedVector2Array())
		_movement = Movement.EXITING


func security_trip_arrived() -> bool:
	return _security_destination.is_finite() and global_position.distance_squared_to(_security_destination) <= 1.0


func security_trip_blocked() -> bool:
	return _security_destination.is_finite() and _security_path.is_empty() and not security_trip_arrived()


func end_security_trip() -> void:
	_security_destination = Vector2.INF
	_security_path.clear()
	_security_waypoint = 0
	_security_routes = null
	if is_governor:
		settle_at_home()
		_set_movement_processing(false)
		return
	if visible and _service == null:
		_activity = Activity.RETURN_HOME
		_movement = Movement.TRAVELING
	_route_revision = -1


func confine_for_crime() -> void:
	end_security_trip()
	_clear_park_state()
	_cancel_route_request()
	_waiting_at_home = false
	if cancel_wait.is_valid():
		cancel_wait.call(self)
	_release_service()
	_prison_confined = true
	_sleeping = false
	_set_workplace(null)
	_afforded_rent_today = null
	_movement = Movement.EXITING
	_wait_remaining = 0.0
	settle_at_home()
	_sync_pedestrian()
	_set_movement_processing(false)


func release_from_prison() -> void:
	_prison_confined = false
	_activity = _daytime_activity()
	_arrival_activity = _activity
	_route_revision = -1
	settle_at_home()
	_set_movement_processing(true)


func remove_from_city() -> void:
	_leave_city()


func is_on_weekly_rest(day := 0, start_minute: Variant = null) -> bool:
	if day == 0:
		day = _day
	return not rest_weekdays.is_empty() and day > 0 and day != rest_skip_day \
		and not _prison_confined and rest_weekdays.has(posmod(day - 1, WEEKDAYS.size())) \
		and (work_start_minute() if start_minute == null else start_minute) >= 0 \
		and weekly_rest_count.is_valid() and int(weekly_rest_count.call()) > 0


func upcoming_rest_days() -> PackedStringArray:
	var days := PackedStringArray()
	for offset in WEEKDAYS.size():
		if is_on_weekly_rest(_day + offset):
			days.append(WEEKDAYS[posmod(_day + offset - 1, WEEKDAYS.size())])
	return days


func apply_rest_to_work_trip() -> void:
	if not is_on_weekly_rest() or _activity != Activity.WORK:
		return
	if _trip_day == _day - 1 and _work_shift_crosses_midnight() and _service != null:
		return
	_activity = Activity.FREE_TIME
	_cancel_work_trip()
	_refresh_home_wake()


func work_start_minute() -> int:
	return _workplace.work_shift_start(_work_shift) if _work_shift >= 0 and has_job() else -1


func update_working_ages(minimum_age: int, maximum_age: int, bans := -1) -> void:
	var could_work := can_work()
	minimum_working_age = minimum_age
	retirement_age = maximum_age
	if bans >= 0:
		work_bans = bans
	_refresh_work_eligibility(could_work)
	_refresh_home_wake()


func grow_older() -> void:
	var could_work := can_work()
	age += 1
	_refresh_work_eligibility(could_work)
	_refresh_home_wake()


func tick_needs() -> void:
	if is_governor:
		if _sleeping:
			energy = minf(100.0, energy + ENERGY_GAIN_PER_HOUR)
			_sleeping = energy < 100.0
		else:
			energy = maxf(0.0, energy - ENERGY_DECAY_PER_HOUR)
			_sleeping = energy <= ENERGY_SEEK_THRESHOLD
		return
	if _prison_confined or is_leaving_city() or _inbound:
		return
	if _sleeping:
		energy = minf(100.0, energy + ENERGY_GAIN_PER_HOUR)
		if pollution_at.is_valid() and home_building != null:
			var pollution: float = pollution_at.call(home_building.global_position)
			if pollution > 0.3:
				var damage := 2 if pollution > 0.7 else 1
				health = maxi(0, health - damage)
		if energy >= 100.0:
			_wake_up()
		return
	var work_due := _work_is_due()
	if _prioritize_work_over_leisure(work_due):
		return
	if _activity == Activity.PARK and is_instance_valid(_park_module):
		leisure = minf(100.0, leisure + LEISURE_GAIN_PER_HOUR)
		if leisure >= 100.0:
			_leave_park()
	else:
		leisure = maxf(0.0, leisure - LEISURE_DECAY_PER_HOUR)
	energy = maxf(0.0, energy - ENERGY_DECAY_PER_HOUR)
	if energy <= ENERGY_SEEK_THRESHOLD:
		_check_sleep_need(work_due)


func _clear_park_state() -> void:
	if is_instance_valid(_park_module):
		_park_module.remove_occupant(get_instance_id())
		_park_module = null


func _leave_park() -> void:
	_clear_park_state()
	_activity = Activity.RETURN_HOME
	_arrival_activity = Activity.RETURN_HOME
	_visit = null
	_route_revision = -1
	_movement = Movement.TRAVELING
	show()
	_set_movement_processing(true)


func _refresh_work_eligibility(could_work: bool) -> void:
	if is_leaving_city():
		return
	if can_work():
		if could_work:
			return
		if not _worked_today and _activity in [Activity.FREE_TIME, Activity.REST_HOME]:
			if _waiting_at_home or _activity == Activity.REST_HOME:
				_clear_service_wait()
			_activity = Activity.WORK
			if _visit == null and _service == null:
				_cancel_route_request()
				_route_revision = -1
	else:
		if not is_work_banned() and age >= minimum_working_age and is_retired() \
				and _arrival_activity == Activity.WORK and _service != null and _wait_remaining > 0.0:
			return
		_set_workplace(null)
		if _activity == Activity.WORK:
			_activity = Activity.FREE_TIME
		_cancel_work_trip()


func _daytime_activity() -> Activity:
	return Activity.WORK if can_work() and not _worked_today and not is_on_weekly_rest() else Activity.FREE_TIME


func _pay_rent_if_due() -> void:
	if _afforded_rent_today == null:
		rent_due.emit()


func begin_day(day: int) -> void:
	if is_governor:
		if _day == 0:
			_birth_day = day
		_day = day
		_ate_today = home_building.feed_governor()
		return
	if _prison_confined:
		_day = day
		_ate_today = true
		return
	if is_leaving_city():
		return
	# Los turnos y los viajes al parque en curso conservan su trayecto al cambiar de día.
	var continuing_work_shift := _arrival_activity == Activity.WORK and _service != null \
		and (_funeral_trip or (_trip_day == day - 1 and (_wait_remaining > 0.0 or _work_shift_crosses_midnight())))
	var continuing_park_trip := _activity == Activity.FREE_TIME \
		and _arrival_activity == Activity.PARK \
		and _visit != null and _trip_day == day - 1
	var continuing_trip := continuing_work_shift or continuing_park_trip or governor_food_errand
	if not continuing_trip:
		_last_boarded_line = 0
		_prepaid_line = 0
		_release_service()
	_cancel_route_request()
	if is_retired() and not continuing_work_shift:
		_set_workplace(null)
	if _movement == Movement.WAITING_FOR_TRAM and not continuing_trip:
		_movement = Movement.TRAVELING
	if _day == 0:
		_birth_day = day
	_day = day
	_ate_today = false
	_eat_from_family_stock()
	_afforded_rent_today = null
	_afforded_transport_today = true
	_worked_today = false
	_visited_neighbor_today = false
	_neighbor_visit_decision = NeighborVisitDecision.PENDING
	if not rest_weekdays.is_empty() or (_day - 1) % WEEKDAYS.size() == 0:
		_refresh_home_wake()
	if continuing_trip or _sleeping:
		return
	if _activity == Activity.PARK:
		# Quien está en el parque conserva su actividad y su física suspendida.
		return
	if not _is_returning_home():
		_clear_service_wait()
		_activity = _daytime_activity()
	_visit = null
	_route_revision = -1


func on_building_demolished(building: Polygon2D) -> void:
	if building == home_building:
		_leave_city()
		return
	on_building_entrance_closed(building, building)


func on_park_demolished() -> void:
	if _activity != Activity.PARK:
		return
	_park_module = null
	_activity = Activity.RETURN_HOME
	_arrival_activity = Activity.RETURN_HOME
	_visit = null
	_route_revision = -1
	_movement = Movement.TRAVELING
	show()
	_set_movement_processing(true)


func on_building_entrance_closed(building: Polygon2D, exit_building: Polygon2D) -> void:
	if is_queued_for_deletion():
		return
	if _workplace == building:
		var employment: ServiceQueue = exit_building.employment_service()
		_set_workplace(exit_building if exit_building != building and employment != null
			and employment.has_job_opening() else null, false, _work_shift)
	if _visit != null and _visit.building == building:
		_release_service()
		if _movement == Movement.WAITING_FOR_TRAM:
			_movement = Movement.TRAVELING
		_visit = null
		_route_revision = -1
	if not is_using_entrance(building):
		if _door_building == building:
			_door_building = home_building
		return
	_door_building = home_building
	global_position = Routes.access_point(exit_building)
	reset_physics_interpolation()
	_release_service()
	_clear_service_wait()
	_movement = Movement.TRAVELING
	_route_revision = -1
	show()


func is_using_entrance(building: Polygon2D) -> bool:
	return _door_building == building and _movement in [
		Movement.ENTERING, Movement.EXITING, Movement.PARKING,
	]


func on_tram_demolished(line: Routes.TramLine, replacement_number := 0) -> void:
	if _last_boarded_line == line.line_number:
		_last_boarded_line = 0
	if _prepaid_line == line.line_number:
		_prepaid_line = replacement_number
	if _tram == line:
		_prepaid_line = replacement_number
		global_position = line.car_position(get_instance_id())
		reset_physics_interpolation()
		_release_tram_seat()
		_movement = Movement.TRAVELING
		show()
	elif _visit == null or _visit.tram != line:
		return
	elif _movement == Movement.WAITING_FOR_TRAM:
		_release_tram_wait()
		_movement = Movement.TRAVELING
	_release_service()
	_visit = null
	_route_revision = -1
	_sync_pedestrian()


func is_leaving_city() -> bool:
	return _leaving_city


static func saved_leaving_city(state: Dictionary) -> bool:
	return state.get("leaving_city", int(state.get("days_without_food", 0)) >= LEGACY_DEPARTURE_DAYS_WITHOUT_FOOD)


func start_family_departure() -> void:
	if not is_leaving_city():
		_leaving_city = true
		_start_departure()


func _start_departure() -> void:
	age_limit_day = 0
	if _activity == Activity.PARK:
		# Reactiva la física suspendida en el parque y libera la plaza.
		_clear_park_state()
		_set_movement_processing(true)
	if _funeral_trip:
		_funeral_trip = false
		end_security_trip()
	_cancel_route_request()
	_sleeping = false
	_waiting_at_home = false
	_set_workplace(null)
	_release_service()
	_wait_remaining = 0.0
	if cancel_wait.is_valid() and cancel_wait.call(self):
		_set_movement_processing(true)
	if _movement == Movement.ENTERING:
		_movement = Movement.EXITING
	elif _movement != Movement.EXITING and _movement != Movement.RIDING_TRAM:
		_movement = Movement.TRAVELING
	_visit = null
	_route_revision = -1
	_arrival_activity = Activity.RETURN_HOME
	if _movement == Movement.TRAVELING:
		show()


func _walk_to_city_exit(delta: float) -> void:
	if _crossing_border:
		if _walk_border_segment(city_door, delta):
			_leave_city()
		return
	if _movement == Movement.EXITING:
		var access := Routes.access_point(_door_building)
		# Prepara el trayecto antes de ocupar el acceso.
		if _route_revision != routes.revision:
			routes.queue_route_request(get_instance_id(), _plan_migration.bind(city_exit, home_building, access), "salida de la ciudad")
			return
		if _visit != null and _move_out_of_building(delta):
			_movement = Movement.TRAVELING
			_release_door_access()
		return
	if _advance_migration(city_exit, home_building, delta):
		if not city_door.is_finite():
			_leave_city()
			return
		_crossing_border = true
		_visit = null
		_departure_blocked_time = 0.0
		_sync_pedestrian()


func _walk_border_segment(destination: Vector2, delta: float) -> bool:
	# El umbral es un tramo visual. El planificador sigue usando city_exit.
	global_position = global_position.move_toward(destination, Routes.WALK_SPEED * delta)
	return global_position == destination


func _check_departure_progress(delta: float) -> void:
	if _movement in [Movement.WAITING_FOR_TRAM, Movement.RIDING_TRAM] \
			or global_position.distance_squared_to(_departure_progress_position) >= RADIUS * RADIUS:
		_departure_progress_position = global_position
		_departure_blocked_time = 0.0
		return
	_departure_blocked_time += delta
	if is_equal_approx(_departure_blocked_time, DEPARTURE_BLOCK_LIMIT):
		_departure_blocked_time = DEPARTURE_BLOCK_LIMIT
	elif _departure_blocked_time > DEPARTURE_BLOCK_LIMIT:
		_leave_city()


func _advance_migration(destination: Vector2, anchor: Polygon2D, delta: float) -> bool:
	if _movement == Movement.RIDING_TRAM:
		_ride_tram()
		return false
	if _movement == Movement.WAITING_FOR_TRAM:
		_wait_for_tram(true)
		return false
	if _route_revision != routes.revision:
		routes.queue_route_request(get_instance_id(), _plan_migration.bind(destination, anchor), "migración")
		return false
	if _visit == null:
		return false
	var remaining := delta
	while _waypoint < _visit.points.size():
		var target := _travel_target()
		var speed := routes.walking_speed(global_position)
		var duration := minf(remaining, global_position.distance_to(target) / speed)
		if not _step_to_travel_target(target, speed * remaining, duration, speed):
			return false
		remaining -= duration
		_waypoint += 1
	if _visit.tram != null:
		_movement = Movement.WAITING_FOR_TRAM
		return false
	return true


func _plan_migration(request: Routes.RouteRequest, destination: Vector2, anchor: Polygon2D, start := Vector2.INF) -> void:
	var origin := start if start.is_finite() else global_position
	var trip := await routes.find_migration_trip(origin, destination, transport_preferences, request)
	if not routes.request_is_current(request):
		return
	_visit = trip
	if _visit != null:
		# La vivienda identifica el viaje en la partida, también cuando el destino es la salida.
		_visit.building = anchor
	_waypoint = 0
	_route_revision = request.revision


func _leave_city() -> void:
	if is_queued_for_deletion():
		return
	_cancel_route_request()
	_set_workplace(null)
	_release_service()
	_release_tram_wait()
	_release_tram_seat()
	_waiting_at_home = false
	if cancel_wait.is_valid():
		cancel_wait.call(self)
	_set_movement_processing(false)
	hide()
	queue_free()
	departed.emit()


func _physics_process(delta: float) -> void:
	advance_movement_tick(delta)


func use_movement_scheduler(schedule: Callable) -> void:
	_movement_processing = is_physics_processing()
	_schedule_movement = schedule
	set_physics_process(false)
	_schedule_movement.call(self, _movement_processing)


func _set_movement_processing(enabled: bool) -> void:
	_movement_processing = enabled
	if _schedule_movement.is_valid():
		if not _exiting_tree:
			_schedule_movement.call(self, enabled)
	else:
		set_physics_process(enabled)


func advance_movement_tick(delta: float) -> void:
	if _resumed_physics_frame >= 0:
		if _resumed_physics_frame == Engine.get_physics_frames():
			return
		_resumed_physics_frame = -1
	_advance_movement(delta)


func _advance_movement(delta: float) -> void:
	if _inbound:
		return
	_replan_cooldown = maxf(0.0, _replan_cooldown - delta)
	_move_for_activity(delta)
	if _route_revision != routes.revision:
		# Una ruta pendiente no es una recuperación: conserva la espera y la prioridad.
		_blocked_this_step = false
	elif _blocked_this_step or _blocked_target.is_finite():
		_finish_pedestrian_step(delta)


func _move_for_activity(delta: float) -> void:
	if _prison_confined:
		return
	if _security_destination.is_finite():
		_advance_security_trip(delta)
		return
	if is_governor:
		return
	if is_leaving_city():
		if not _departure_progress_position.is_finite():
			_departure_progress_position = global_position
		_walk_to_city_exit(delta)
		if not is_queued_for_deletion() and not _crossing_border:
			_check_departure_progress(delta)
		return
	if _sleeping:
		return

	# Godot llama a esta función en cada actualización de física.
	# Si el habitante está de visita, espera antes de buscar otro destino.
	if _door_building == null:
		return
	if _wait_remaining > 0.0:
		_wait_remaining -= delta
		if _wait_remaining <= 0.0 and _service != null:
			_complete_service()
		return
	var work_due := _work_is_due()
	_prioritize_work_over_leisure(work_due)

	if _is_inside_home():
		_eat_from_family_stock()

	if _movement in [Movement.EXITING, Movement.TRAVELING, Movement.PARKING]:
		var sleep_check_needed := work_due or _activity == Activity.SLEEP_HOME \
			or (_activity != Activity.RENT_HOME and energy <= ENERGY_SEEK_THRESHOLD)
		if sleep_check_needed:
			_check_sleep_need(work_due)
		if _sleeping:
			return
		if _activity == Activity.REST_HOME and _is_inside_home():
			_activity = _daytime_activity()
			_wait_at_home()
			return
		if _waiting_at_home:
			_schedule_home_wake()
			return
		if _activity == Activity.FREE_TIME and not governor_food_errand and _finished_daily_activities() \
				and leisure >= LEISURE_SEEK_THRESHOLD:
			if _is_inside_home():
				if not can_work() or is_on_weekly_rest():
					_pay_rent_if_due()
				_wait_at_home()
				return
			_activity = Activity.RETURN_HOME
			_cancel_route_request()
			_route_revision = -1

	var leaving_home := _movement == Movement.EXITING and _door_building == home_building
	if not work_due and _activity == Activity.WORK and (_visit == null or _arrival_activity == Activity.WORK) \
			and (leaving_home or _movement == Movement.TRAVELING) \
			and current_hour.is_valid() and _hour_now() < _work_departure_hour() \
			and not (_work_shift_crosses_midnight() and _trip_day == _day - 1 and _visit != null):
		if _visit == null and _is_inside_home() \
				and (leisure < LEISURE_SEEK_THRESHOLD or _can_shop_for_family()):
			_activity = Activity.FREE_TIME
			_arrival_activity = Activity.FREE_TIME
			_route_revision = -1
		elif _visit == null and not _is_inside_home():
			_cancel_route_request()
			_activity = Activity.REST_HOME
			_route_revision = -1
			_movement = Movement.TRAVELING
			return
		elif _visit == null:
			_wait_at_home()
			return
		else:
			return
	if leaving_home and (_activity == Activity.WORK or _is_inside_home()) and not _is_returning_home():
		if _route_revision != routes.revision:
			if _activity == Activity.WORK and _route_revision >= 0 and _visit != null \
					and routes.commute_leg_is_passable(_visit):
				_route_revision = routes.revision
			else:
				routes.queue_route_request(get_instance_id(), _resolve_route_request.bind(true), ROUTE_ACTIVITY_NAMES[_activity])
				return
		if _visit == null:
			if _is_inside_home() and _can_retry_daytime_trip():
				_retry_service_trip(delta)
			elif not _is_inside_home():
				_activity = Activity.REST_HOME
				_route_revision = -1
				_movement = Movement.TRAVELING
			elif _activity == Activity.FREE_TIME:
				_wait_at_home()
			return

	# Dentro del cuadrado, cruza únicamente el acceso asignado.
	match _movement:
		Movement.EXITING:
			if not visible and _activity == Activity.RENT_HOME and _arrival_activity == Activity.WORK \
					and _work_shift >= 0 and _door_building == _workplace:
				var exit_delay: float = _workplace.shift_exit_delay_minutes()
				if exit_delay > 0.0 and _work_shift_elapsed() < WORK_SHIFT_MINUTES + exit_delay:
					return
			if _move_out_of_building(delta):
				_movement = Movement.TRAVELING
				_release_door_access()
			return
		Movement.ENTERING:
			if _move_to_access(_door_building.global_position, delta):
				_complete_arrival()
				_movement = Movement.EXITING
			return
		Movement.WAITING_FOR_TRAM:
			_wait_for_tram()
			return
		Movement.RIDING_TRAM:
			_ride_tram()
			return

	if routes == null:
		return
	if _route_revision != routes.revision:
		if _route_revision >= 0 and _visit != null \
				and routes.can_keep_walking_visit(_visit, global_position, _waypoint):
			_route_revision = routes.revision
		else:
			_release_door_access()
			_release_tram_access()
			routes.queue_route_request(get_instance_id(), _resolve_route_request, ROUTE_ACTIVITY_NAMES[_activity])
			return
	if _visit == null:
		_release_door_access()
		_release_tram_access()
		_recover_unwalkable_position()
		if governor_food_errand:
			_retry_service_trip(delta)
		elif _activity in [Activity.WORK, Activity.FREE_TIME]:
			if _activity == Activity.FREE_TIME and _is_inside_home():
				_wait_at_home()
			else:
				_activity = Activity.REST_HOME
				_route_revision = -1
		elif _is_returning_home():
			_retry_service_trip(delta)
		return

	if defer_walking.is_valid() and _waypoint < _visit.points.size() \
			and _visit.tram == null and not _near_arrival_door(_visit.points.point_at(_waypoint)) \
			and defer_walking.call(self, _visit.points.point_at(_waypoint), delta):
		_deferred_visit = _visit
		_set_movement_processing(false)
		return

	var remaining := delta
	while _waypoint < _visit.points.size():
		if not _walk_segment_start.is_finite():
			_walk_segment_start = global_position
		var target := _lane_target(_travel_target(), _walk_segment_start)
		var distance := global_position.distance_to(target)
		var speed := routes.walking_speed(global_position)
		if not _step_to_travel_target(target, speed * remaining, minf(remaining, distance / speed), speed):
			return
		routes.remember_walked_segment(_walk_segment_start, global_position)
		remaining -= distance / speed
		_waypoint += 1

	if _visit.tram != null:
		_movement = Movement.WAITING_FOR_TRAM
		return

	# La ruta exterior termina en la entrada del cuadrado.
	if _arrival_activity == Activity.PARK:
		_arrive_at_park()
		return
	if _arrival_activity == Activity.WORK and _service != null and _workplace != null:
		if _workplace != _visit.building or not _service.admit_employee(get_instance_id()):
			_cancel_work_trip()
			return
	elif _service != null:
		_service.admit(get_instance_id())
	_door_building = _visit.building
	_movement = Movement.ENTERING
	_visit = null
	_route_revision = -1


func _arrive_at_park() -> void:
	var park := _visit.building
	if park == null or not park.has_method("try_add_occupant") or not park.try_add_occupant(get_instance_id()):
		# El parque se llenó mientras viajábamos; volvemos a casa.
		_visit = null
		_route_revision = -1
		_activity = Activity.RETURN_HOME
		_arrival_activity = Activity.RETURN_HOME
		return
	_park_module = park
	_park_offset = park.random_point_inside(_park_rng) - park.global_position
	global_position = park.global_position + _park_offset
	reset_physics_interpolation()
	_visit = null
	_route_revision = -1
	_activity = Activity.PARK
	_arrival_activity = Activity.PARK
	_movement = Movement.TRAVELING
	show()
	_sync_pedestrian()
	# Física suspendida: el mapa actualiza sus necesidades cada hora con tick_needs().
	_set_movement_processing(false)


func _advance_security_trip(delta: float) -> void:
	if _service != null and _wait_remaining > 0.0:
		_wait_remaining -= delta
		if _wait_remaining <= 0.0:
			if not _funeral_trip:
				_complete_service()
				end_security_trip()
				return
			_wait_remaining = 0.0
	if _movement == Movement.EXITING:
		if _move_out_of_building(delta):
			_movement = Movement.TRAVELING
			_release_door_access()
			show()
		return
	if _security_revision != _security_routes.revision:
		var started_at := Time.get_ticks_usec() if routes.route_measurement else 0
		_security_path = _security_routes.find_path(global_position, _security_destination)
		if routes.route_measurement:
			routes.measure_security_route(started_at)
		_security_waypoint = 0
		_security_revision = _security_routes.revision
	var remaining := delta
	while _security_waypoint < _security_path.size() and remaining > 0.0:
		var target := _security_path[_security_waypoint]
		var speed := routes.walking_speed(global_position)
		var duration := minf(remaining, global_position.distance_to(target) / speed)
		if not _step_toward(target, speed * remaining, duration, PEDESTRIAN_SPACING_DELAY, speed):
			return
		remaining -= duration
		_security_waypoint += 1


func _can_retry_daytime_trip() -> bool:
	return _activity == Activity.WORK or (_activity == Activity.FREE_TIME and (
		_can_shop_for_family() or _wants_to_visit_neighbor()
	))


func is_retrying_route() -> bool:
	# El panel puede actualizarse antes del paso de física del habitante.
	return _last_service_retry_frame >= Engine.get_physics_frames() - 1 \
		and _visit == null and _service_retry_remaining > 0.0 \
		and _movement_processing and can_process() and is_instance_valid(routes) \
		and _route_revision == routes.revision


func _retry_service_trip(delta: float) -> void:
	_last_service_retry_frame = Engine.get_physics_frames()
	_service_retry_remaining -= delta
	if _service_retry_remaining <= 0.0:
		_route_revision = -1


func _recover_unwalkable_position() -> void:
	# Sin ruta y sobre suelo no transitable (el margen de un edificio o su interior),
	# el planificador rechaza el origen en is_walkable() y el habitante reintentaría
	# para siempre. Se le desplaza al punto transitable más cercano para que pueda
	# rehacer el camino. Quien está dentro de un edificio de forma legítima no entra
	# aquí: su movimiento no es TRAVELING o está en su casa.
	if routes == null or _visit != null or _movement != Movement.TRAVELING \
			or _sleeping or _prison_confined or is_leaving_city() or _inbound \
			or _crossing_border or _is_inside_home():
		return
	if routes.is_walkable(global_position):
		return
	var fallback := global_position
	for building in [_door_building, home_building]:
		if building != null and is_instance_valid(building) and building.has_node("Entrance"):
			fallback = Routes.access_point(building)
			break
	var target := routes.snap_to_obstacle_edge(global_position, fallback, UNWALKABLE_RECOVERY_DISTANCE)
	if not routes.is_walkable(target):
		return
	global_position = target
	unwalkable_recoveries += 1
	reset_physics_interpolation()
	_reset_pedestrian_detour()
	_sync_pedestrian()


func resume_walking(steps: int, step_delta: float, advance_current_tick: bool) -> void:
	if is_queued_for_deletion():
		return
	var visit := _deferred_visit
	_deferred_visit = null
	_set_movement_processing(true)
	_apply_deferred_walk(visit, steps, step_delta)
	if advance_current_tick:
		# Godot puede incorporar al habitante al grupo de física en el siguiente paso.
		_resumed_physics_frame = Engine.get_physics_frames()
		_advance_movement(step_delta)


func _apply_deferred_walk(visit: Routes.Visit, steps: int, step_delta: float) -> void:
	if steps <= 0 or visit != _visit or _movement != Movement.TRAVELING \
			or _route_revision != routes.revision:
		return
	var start := global_position
	if not _walk_segment_start.is_finite():
		_walk_segment_start = start
	var target := _lane_target(_travel_target(), _walk_segment_start)
	var stride := Routes.WALK_SPEED * step_delta
	var end := start.move_toward(target, stride * steps)
	if _is_final_door_waypoint():
		var access := _visit.points.point_at(_waypoint)
		var start_distance := start.distance_to(access)
		if start_distance > Routes.DOOR_SLOT_DISTANCE and end.distance_to(access) < Routes.DOOR_SLOT_DISTANCE:
			# El lote no puede saltarse la cola: como máximo llega al límite de solicitud de ranura.
			end = start.move_toward(access, start_distance - Routes.DOOR_SLOT_DISTANCE)
	if routes.pedestrian_detail_applies(start, end):
		for step in steps:
			var arrived := _step_to_travel_target(target, stride, step_delta)
			_finish_pedestrian_step(step_delta)
			if arrived or _waiting_for_door_slot() or _route_revision != routes.revision:
				break
		return
	walked_batch.emit(start, (end - start) / float(steps), steps, step_delta)
	global_position = end
	reset_physics_interpolation()


func _wait_for_tram(allow_debt := false) -> void:
	if _route_revision != routes.revision:
		_movement = Movement.TRAVELING
		return
	var prepaid := _prepaid_line == _visit.tram.line_number
	var fare := 0 if prepaid else _visit.tram.fare
	if not allow_debt and fare > maxi(0, money):
		_afforded_transport_today = false
		_walk_instead_of_tram()
	elif _visit.tram.try_board(_visit.boarding_stop, _visit.alighting_stop, get_instance_id(),
			visual_appearance(), money, prepaid, allow_debt):
		_tram = _visit.tram
		_last_boarded_line = _tram.line_number
		_prepaid_line = 0
		_alighting_stop = _visit.alighting_stop
		money -= fare
		_movement = Movement.RIDING_TRAM
		_sync_pedestrian()


func _walk_instead_of_tram() -> void:
	_movement = Movement.TRAVELING
	_visit = routes.find_visit(global_position, _visit.building, transport_preferences, -1)
	_waypoint = 0
	if _visit == null:
		_release_service()
		_route_revision = -1


func _ride_tram() -> void:
	global_position = _tram.car_position(get_instance_id())
	if not _tram.is_boarding(_alighting_stop, get_instance_id()):
		return
	var stop := _tram.stop_position(_alighting_stop)
	var exit := routes.pedestrian_alighting_point(get_instance_id(), stop)
	if not exit.is_finite():
		return
	_release_tram_seat()
	global_position = exit
	reset_physics_interpolation()
	show()
	_sync_pedestrian()
	_movement = Movement.TRAVELING
	if _visit != null:
		var after_tram := _visit.after_tram
		_visit.tram = null
		_visit.points = after_tram
		if exit != stop and not after_tram.is_empty():
			# Continúa desde la ranura de salida; no vuelve a apelotonarse en la parada.
			var path := routes.find_path(exit, after_tram.last())
			if path.is_empty():
				_visit.points = after_tram.with_first(stop)
			else:
				_visit.points = Routes.RoutePoints.new(path, false, mini(1, path.size()))
		_waypoint = 0


func _move_out_of_building(delta: float) -> bool:
	var access := Routes.access_point(_door_building)
	var exit_request := _door_slot_building == _door_building
	var has_exit_slot := exit_request and _door_slot >= 0
	# Quien ya tiene una ranura de salida continúa hacia ella aunque ya sea visible.
	if not exit_request and (visible or global_position.distance_to(access) > Routes.DOOR_SLOT_DISTANCE):
		return _move_to_access(access, delta)
	var frame := Engine.get_physics_frames()
	var priority := _blocked_time + Routes.DOOR_EXIT_PRIORITY
	if not exit_request:
		_exit_slot_attempt = 0
		_exit_slot_retry_frame = -1
		_release_door_access()
		_door_slot_building = _door_building
	if has_exit_slot and not visible and frame >= _exit_slot_retry_frame:
		var assigned := routes.door_slot_position(_door_building, _door_slot)
		var approach := global_position.move_toward(assigned, Routes.DOOR_APPROACH_STEP)
		if not routes.pedestrian_step_is_clear(get_instance_id(), approach, approach, 0.5, true, priority):
			# La multitud cambió desde la asignación: espera un poco y prueba otra salida.
			_exit_slot_attempt += 1
			_release_door_access()
			_door_slot_building = _door_building
			has_exit_slot = false
	if not has_exit_slot:
		var preferred := posmod(_preferred_slot(Routes.DOOR_SLOT_SEARCH_COUNT)
			+ _exit_slot_attempt * 7, Routes.DOOR_SLOT_SEARCH_COUNT)
		_door_slot = routes.request_door_slot(get_instance_id(), _door_building,
			preferred, global_position, priority, true)
		_door_slot_reached = false
		if _door_slot >= 0:
			_exit_slot_retry_frame = frame + 15
	if _door_slot < 0:
		# Sin espacio exterior se espera dentro; no se consume el acceso ni se ocupan píxeles ocultos.
		_clear_exit_reservation()
		routes.release_door_crossing(get_instance_id(), _door_building)
		_record_pedestrian_block(access, delta)
		return false
	var slot := routes.door_slot_position(_door_building, _door_slot)
	if not _move_to_access(slot, delta):
		return false
	_door_slot_reached = true
	_continue_route_from_exit_slot(slot)
	return true


func _continue_route_from_exit_slot(slot: Vector2) -> void:
	_walk_segment_start = global_position
	_lane_geometry_check = false
	if _security_destination.is_finite():
		# La ruta de seguridad se recalcula desde la ranura, no desde el interior.
		_security_revision = -1
		return
	if _visit == null or _waypoint >= _visit.points.size():
		return
	var points := _visit.points.to_packed()
	if points[_waypoint].distance_to(Routes.access_point(_door_building)) > DOOR_ARRIVAL_RADIUS:
		# Las rutas guardadas pueden llevar el acceso desplazado por el carril.
		return
	var duration := _visit.points.duration
	var next := _waypoint + 1
	if next >= points.size():
		points[_waypoint] = slot
	elif routes.pedestrian_detour_is_clear(slot, points[next], points[next]):
		# Sustituye el acceso por la ranura y conserva el resto de la ruta calculada.
		points[_waypoint] = slot
		_waypoint = next
	else:
		# Si el siguiente tramo no cabe, el acceso sigue siendo un punto intermedio.
		points.insert(_waypoint, slot)
		_waypoint += 1
	_visit.points = Routes.RoutePoints.new(points, false, 0, duration)


func _move_to_access(target: Vector2, delta: float) -> bool:
	var position_before_step := global_position
	var speed := routes.walking_speed(position_before_step)
	var distance := speed * delta
	var candidate := position_before_step.move_toward(target, distance)
	# Dentro del edificio se comparte el acceso sin dibujar a los habitantes.
	var right_edge := _door_building.polygon[2].x
	var entrance := _door_building.get_node("Entrance") as Polygon2D
	var outside := entrance.to_local(candidate).x >= right_edge + RADIUS
	var approaching_exit := _movement == Movement.EXITING and candidate != position_before_step \
		and candidate.distance_to(target) <= Routes.DOOR_SLOT_DISTANCE \
		and candidate.distance_to(target) < position_before_step.distance_to(target)
	var priority := _blocked_time + (Routes.DOOR_EXIT_PRIORITY if _movement == Movement.EXITING else 0.0)
	var completion := visible and position_before_step.distance_to(Routes.access_point(_door_building)) <= RADIUS
	if not approaching_exit and not outside and not visible:
		_clear_exit_reservation()
	if (outside or visible or approaching_exit) and candidate != position_before_step:
		_door_slot_building = _door_building
		if not routes.door_crossing_allowed(get_instance_id(), _door_building, priority, completion):
			_clear_exit_reservation()
			_record_pedestrian_block(target, delta)
			return false
		if approaching_exit and not visible:
			# Solo el titular reserva espacio: los visibles deben ceder antes de que aparezca.
			var reservation := candidate if outside else target
			if reservation != _exit_reservation:
				_exit_reservation = reservation
				_sync_pedestrian()
	if (outside or visible) and candidate != position_before_step:
		# El primer paso oculto comprueba el punto donde aparecera; después se comprueba todo el segmento visible.
		var spacing_start := candidate if outside and not visible else position_before_step
		if not routes.pedestrian_step_is_clear(get_instance_id(), spacing_start, candidate, 1.0, true, priority):
			_record_pedestrian_block(target, delta)
			var relaxed_clear := _relaxed_pedestrian_step_is_clear(spacing_start, candidate, ACCESS_SPACING_DELAY, priority)
			if not relaxed_clear:
				if visible and _movement == Movement.EXITING:
					# La salida visible usa la misma recuperación local que el resto del recorrido.
					var before_recovery := global_position
					var recovered := _step_toward(target, distance, delta, ACCESS_SPACING_DELAY, speed)
					if global_position != before_recovery:
						return recovered
				_clear_exit_reservation()
				routes.release_door_crossing(get_instance_id(), _door_building)
				return false
	global_position = candidate
	visible = outside
	if visible:
		_clear_exit_reservation()
	# La conversión a coordenadas del módulo puede redondear la posición asignada.
	var reached := candidate == target
	if reached:
		_reset_pedestrian_detour()
	return reached


func _is_returning_home() -> bool:
	return _activity in [Activity.RENT_HOME, Activity.RETURN_HOME, Activity.SLEEP_HOME] \
		or (_activity == Activity.REST_HOME and not _is_inside_home())


func _is_inside_home() -> bool:
	return home_building != null and _door_building == home_building \
		and global_position.is_equal_approx(home_building.global_position)


func _finished_daily_activities() -> bool:
	var finished_visiting := _visited_neighbor_today or _neighbor_visit_decision == NeighborVisitDecision.SKIP
	return _ate_today and not _can_shop_for_family() \
		and leisure > 50.0 \
		and (not can_work() or ((_worked_today or is_on_weekly_rest()) and finished_visiting))


func _wants_to_visit_neighbor() -> bool:
	if not is_working_age() or not _ate_today or _visited_neighbor_today:
		return false
	if _neighbor_visit_decision == NeighborVisitDecision.PENDING:
		_neighbor_visit_decision = NeighborVisitDecision.VISIT \
				if randi_range(1, 100) <= NEIGHBOR_VISIT_PERCENT else NeighborVisitDecision.SKIP
	return _neighbor_visit_decision == NeighborVisitDecision.VISIT


static func _invalidate_hour_caches() -> void:
	_hour_generation += 1


func _hour_now() -> float:
	if not current_hour.is_valid():
		_hour_cache_generation = -1
		return 0.0
	if _hour_cache_generation != _hour_generation:
		_hour_cache_generation = _hour_generation
		_hour_cache_value = float(current_hour.call())
	return _hour_cache_value


func _work_is_due() -> bool:
	if governor_food_errand or not can_work() or _worked_today or not current_hour.is_valid():
		return false
	var start := work_start_minute()
	if is_on_weekly_rest(0, start):
		return false
	var minute := _hour_now() * 60.0
	var departure := _work_departure_hour(start) * 60.0
	var end := (float(start) if start >= 0 else departure) + WORK_SHIFT_MINUTES
	var elapsed := posmod(minute - departure, MINUTES_PER_DAY)
	var until_end := end - departure
	return elapsed < until_end


func _prioritize_work_over_leisure(work_due: Variant = null) -> bool:
	if work_due == null:
		work_due = _work_is_due()
	# Deja terminar el regreso tras una búsqueda fallida antes de intentar trabajar otra vez.
	if _activity == Activity.REST_HOME and not _is_inside_home():
		return false
	if not work_due or _wait_remaining > 0.0:
		return false
	if _activity != Activity.PARK and (_activity not in [
		Activity.FREE_TIME, Activity.RETURN_HOME, Activity.REST_HOME,
	] or _movement not in [Movement.EXITING, Movement.TRAVELING, Movement.PARKING]):
		return false
	if _waiting_at_home and cancel_wait.is_valid():
		cancel_wait.call(self)
	if _activity == Activity.PARK:
		_leave_park()
	_cancel_route_request()
	_release_service()
	_deferred_visit = null
	_visit = null
	_waiting_at_home = false
	_activity = Activity.WORK
	_arrival_activity = Activity.WORK
	_route_revision = -1
	_movement = Movement.EXITING if _is_inside_home() else Movement.TRAVELING
	_set_movement_processing(true)
	return true


func _check_sleep_need(work_due: Variant = null) -> void:
	if governor_food_errand or _sleeping or _prison_confined or is_leaving_city() or _inbound or _funeral_trip \
			or _security_destination.is_finite() or _wait_remaining > 0.0 \
			or _movement in [Movement.ENTERING, Movement.WAITING_FOR_TRAM, Movement.RIDING_TRAM]:
		return
	if work_due == null:
		work_due = _work_is_due()
	if energy > ENERGY_SEEK_THRESHOLD and _activity != Activity.SLEEP_HOME \
			and _activity != Activity.RENT_HOME and not work_due:
		return
	if (_waiting_at_home or _activity == Activity.REST_HOME) and _is_inside_home() and work_due:
		_wake_up()
		return
	if _activity == Activity.SLEEP_HOME:
		if work_due and not _is_inside_home():
			_cancel_route_request()
			_release_service()
			_visit = null
			_activity = Activity.WORK
			_arrival_activity = Activity.WORK
			_route_revision = -1
			return
		if _is_inside_home():
			if work_due:
				_activity = _daytime_activity()
				_arrival_activity = _activity
			else:
				_start_sleep()
		return
	if energy > ENERGY_SEEK_THRESHOLD or _activity == Activity.RENT_HOME or work_due:
		return
	if _waiting_at_home or _activity in [Activity.RETURN_HOME, Activity.REST_HOME]:
		_activity = Activity.SLEEP_HOME
		_arrival_activity = Activity.SLEEP_HOME
	elif _activity == Activity.PARK:
		_leave_park()
		_activity = Activity.SLEEP_HOME
		_arrival_activity = Activity.SLEEP_HOME
	else:
		_cancel_route_request()
		_release_service()
		_visit = null
		_route_revision = -1
		_activity = Activity.SLEEP_HOME
		_arrival_activity = Activity.SLEEP_HOME
	if _is_inside_home():
		_start_sleep()


func _wait_at_home() -> void:
	if not _is_inside_home():
		return
	_cancel_route_request()
	_visit = null
	_arrival_activity = _activity
	_route_revision = -1
	_movement = Movement.EXITING
	_waiting_at_home = true
	_schedule_home_wake()


func _start_sleep() -> void:
	if not _is_inside_home():
		return
	_waiting_at_home = false
	if cancel_wait.is_valid():
		cancel_wait.call(self)
	if not can_work():
		_pay_rent_if_due()
	_sleeping = true
	_activity = _daytime_activity()
	_arrival_activity = _activity
	hide()
	_schedule_home_wake()


func _wake_up() -> void:
	var waking_rest := _waiting_at_home or (_activity == Activity.REST_HOME and _is_inside_home())
	if not _sleeping and not waking_rest:
		return
	_sleeping = false
	_waiting_at_home = false
	if cancel_wait.is_valid():
		cancel_wait.call(self)
	_activity = _daytime_activity()
	_arrival_activity = _activity
	_route_revision = -1
	_set_movement_processing(true)


func _schedule_home_wake() -> void:
	if _exiting_tree or not _is_inside_home() \
			or not (_sleeping or _waiting_at_home or _activity == Activity.REST_HOME):
		return
	if is_leaving_city() or _inbound:
		return
	if not _sleeping:
		_waiting_at_home = true
	if can_work() and current_hour.is_valid() and schedule_wait.is_valid():
		var duration := 0.0
		if not _work_is_due():
			var minute := _hour_now() * 60.0
			var departure := _work_departure_hour() * 60.0
			var offset := 0
			if _worked_today or departure <= minute:
				offset = 1
			while is_on_weekly_rest(_day + offset):
				offset += 1
			departure += offset * MINUTES_PER_DAY
			duration = maxf(0.0, (departure - minute) / MINUTES_PER_SECOND)
		if schedule_wait.call(self, duration, true):
			_set_movement_processing(false)
			return
	_set_movement_processing(false)


func _refresh_home_wake() -> void:
	if is_governor or _exiting_tree or _prison_confined or is_leaving_city() or _inbound:
		return
	if not _is_inside_home() or not (_sleeping or _waiting_at_home or _activity == Activity.REST_HOME):
		return
	if cancel_wait.is_valid():
		cancel_wait.call(self)
	_schedule_home_wake()


func _schedule_timed_wait() -> void:
	if not schedule_wait.is_valid() or is_leaving_city() or _inbound:
		return
	if _wait_remaining > 0.0 and _arrival_activity in [
		Activity.WORK, Activity.BUY_FOOD, Activity.VISIT_NEIGHBOR,
	]:
		if schedule_wait.call(self, _wait_remaining, false):
			_set_movement_processing(false)


func finish_timed_wait() -> void:
	_set_movement_processing(true)
	# El mapa vence la espera antes de que los habitantes procesen este paso.
	_resumed_physics_frame = Engine.get_physics_frames()
	if _sleeping or _waiting_at_home or (_activity == Activity.REST_HOME and _is_inside_home()):
		_wake_up()
		return
	if _wait_remaining <= 0.0:
		return
	_wait_remaining = 0.0
	if _service != null:
		_complete_service()


func _clear_service_wait() -> void:
	var clearing_home_wait := _waiting_at_home or _activity == Activity.REST_HOME
	if (_wait_remaining > 0.0 or clearing_home_wait) \
			and not _sleeping and cancel_wait.is_valid():
		if cancel_wait.call(self):
			_set_movement_processing(true)
	if clearing_home_wait:
		_waiting_at_home = false
		if not _sleeping:
			_set_movement_processing(true)
	_wait_remaining = 0.0


func _saved_wait_remaining(duration: float) -> float:
	if duration > 0.0 and remaining_wait.is_valid():
		return remaining_wait.call(self, duration)
	return maxf(0.0, duration)


func _queue_night_work_route() -> void:
	if not current_hour.is_valid() or routes == null \
			or not is_instance_valid(_workplace) or not _is_inside_home():
		return
	if _work_route_warmup_day == _day and _work_route_warmup_revision == routes.revision \
			and _work_route_warmup_network == routes.commute_network_revision:
		return
	var minute := _hour_now() * 60.0
	if minute < get_instance_id() % WORK_ROUTE_NIGHT_MINUTES or minute >= WORK_ROUTE_NIGHT_MINUTES:
		return
	if _has_current_commute() and _can_pay_commute() and not _job_review_due() \
			and _work_commute.preferred_fare >= 0 and _work_commute.return_visit.preferred_fare >= 0:
		return
	routes.queue_route_request(get_instance_id(), _warm_work_route, "preparación nocturna", true)


func queue_loading_trip(hour: float, upcoming_hour: float) -> void:
	if _inbound or _crossing_border or _funeral_trip or _door_building == null or _sleeping or _wait_remaining > 0.0:
		return
	if _movement == Movement.TRAVELING and _route_revision != routes.revision:
		if is_leaving_city():
			routes.queue_route_request(get_instance_id(), _plan_migration.bind(city_exit, home_building), "salida de la ciudad")
		elif _route_revision >= 0 and _visit != null and routes.can_keep_walking_visit(_visit, global_position, _waypoint):
			_route_revision = routes.revision
		elif _activity != Activity.WORK or hour >= _work_departure_hour():
			routes.queue_route_request(get_instance_id(), _resolve_route_request, ROUTE_ACTIVITY_NAMES[_activity])
	elif _movement == Movement.EXITING and _door_building == home_building and _activity == Activity.WORK \
			and _visit == null and is_instance_valid(_workplace) and _work_departure_hour() <= upcoming_hour \
			and (not _has_current_commute() or not _can_pay_commute()):
		routes.queue_route_request(get_instance_id(), _prepare_commute, "preparación tras cargar")


func queue_loading_arrival(entrance: Polygon2D) -> void:
	if not _crossing_border and _movement == Movement.TRAVELING and _route_revision != routes.revision:
		routes.queue_route_request(get_instance_id(), _plan_migration.bind(Routes.access_point(entrance), entrance), "llegada a la ciudad")


func _prepare_commute(request: Routes.RouteRequest) -> void:
	if not is_instance_valid(_workplace):
		return
	var commute := await routes.plan_workplace_visit(Routes.access_point(home_building), _workplace,
			home_building, transport_preferences, maxi(0, money), request)
	if routes.request_is_current(request):
		_store_commute(commute)


func _warm_work_route(request: Routes.RouteRequest) -> void:
	if not is_instance_valid(_workplace) or not _is_inside_home():
		return
	_work_route_warmup_day = _day
	_work_route_warmup_revision = request.revision
	_work_route_warmup_network = routes.commute_network_revision
	var start := Routes.access_point(home_building)
	var budget := maxi(0, money)
	if not _has_current_commute() or not _can_pay_commute():
		await _prepare_commute(request)
		if not routes.request_is_current(request):
			return
	if _job_review_due():
		await _review_job(request, start, budget)
	if _work_commute != null and routes.request_is_current(request):
		for leg in [_work_commute, _work_commute.return_visit]:
			if leg.preferred_fare >= 0:
				continue
			var fare := await routes.preferred_commute_fare(leg, transport_preferences, request)
			if not routes.request_is_current(request):
				return
			leg.preferred_fare = fare


func _job_review_due() -> bool:
	return not _funeral_trip and not _works_for_governor() \
		and _day - _last_job_review_day >= JOB_REVIEW_INTERVAL_DAYS


func _works_for_governor() -> bool:
	return has_job() and governor_house.is_valid() and _workplace == governor_house.call()


func can_join_governor_staff() -> bool:
	return can_work() and is_instance_valid(home_building) and is_available_for_security_trip() \
		and not _works_for_governor() and not governor_food_errand and not _security_destination.is_finite() \
		and not (_arrival_activity == Activity.WORK and _service != null and _saved_wait_remaining(_wait_remaining) > 0.0)


func join_governor_staff(house: Polygon2D) -> void:
	_cancel_work_trip()
	if _activity == Activity.WORK:
		_cancel_route_request()
		_route_revision = -1
	_set_workplace(house)


func _review_job(request: Routes.RouteRequest, start: Vector2, budget: int) -> void:
	var current_time := INF
	if _work_commute != null:
		current_time = _work_commute.travel_time + _work_commute.return_visit.travel_time
	var alternative := await routes.find_job_visit(start, home_building,
			transport_preferences, budget, request, _workplace, current_time)
	if not routes.request_is_current(request):
		return
	_last_job_review_day = _day
	if alternative != null:
		_set_workplace(alternative.building)
		if _workplace == alternative.building:
			_store_commute(alternative)


func _store_commute(commute: Routes.Visit) -> void:
	_work_commute = commute
	_commute_revision = routes.revision
	_commute_network_revision = routes.commute_network_revision
	_refresh_home_wake()


func _has_current_commute() -> bool:
	if _work_commute == null or _work_commute.building != _workplace \
			or _commute_network_revision != routes.commute_network_revision:
		return false
	var inbound := _work_commute.return_visit
	if inbound.building != home_building or _work_commute.origin != Routes.access_point(home_building) \
			or inbound.origin != Routes.access_point(_workplace):
		return false
	if _commute_revision == routes.revision:
		return true
	if not routes.commute_leg_is_current(_work_commute, _commute_revision, transport_preferences) \
			or not routes.commute_leg_is_current(inbound, _commute_revision, transport_preferences):
		return false
	_commute_revision = routes.revision
	return true


func _commute_fare(leg: Routes.Visit) -> int:
	return leg.tram.fare if leg.tram != null else 0


func _can_pay_commute() -> bool:
	return _commute_fare(_work_commute) + _commute_fare(_work_commute.return_visit) <= maxi(0, money)


func _saved_work_return(start: Vector2, budget: int) -> Routes.Visit:
	if _activity != Activity.RENT_HOME or _work_commute == null:
		return null
	var inbound := _work_commute.return_visit
	if inbound.building != home_building:
		return null
	if start != inbound.origin:
		# La ranura lateral cambia el primer tramo, pero no el resto del trayecto.
		if not is_instance_valid(_workplace) or _door_building != _workplace \
				or inbound.origin != Routes.access_point(_workplace) \
				or not start.is_equal_approx(_walk_segment_start) or inbound.points.is_empty():
			return null
		var first := inbound.points.point_at(0)
		if not routes.pedestrian_detour_is_clear(start, start, first):
			return null
	if not _has_current_commute() and not routes.commute_leg_is_passable(inbound):
		return null
	if _commute_fare(inbound) > budget:
		return null
	return inbound.for_commute()


func _plan_route(request: Routes.RouteRequest, start: Vector2) -> void:
	if governor_food_errand:
		await _plan_governor_food_trip(request, start)
		return
	var budget := maxi(0, money)
	if _visit != null:
		# Si cambia el mapa, intenta conservar el destino del trayecto actual.
		var updated_visit: Routes.Visit
		if _arrival_activity == Activity.PARK:
			if is_instance_valid(_visit.building):
				updated_visit = await routes.plan_park_visit(start, _visit.building, request)
		else:
			updated_visit = await routes.find_requested_visit(start, _visit.building, transport_preferences, budget, request)
		if not routes.request_is_current(request):
			return
		_visit = updated_visit
		if _visit != null:
			return
	_release_service()

	_trip_day = _day
	_arrival_activity = _activity
	match _activity:
		Activity.WORK:
			await _plan_work_trip(request, start)
			if _visit == null and routes.request_is_current(request):
				await _plan_food_trip(request, start)
		Activity.RENT_HOME, Activity.RETURN_HOME, Activity.SLEEP_HOME, Activity.REST_HOME:
			_visit = _saved_work_return(start, budget)
			if _visit != null:
				return
			var visit := await routes.find_requested_visit(start, home_building, transport_preferences, budget, request)
			if routes.request_is_current(request):
				_visit = visit
		Activity.FREE_TIME:
			await _plan_food_trip(request, start)
			if _visit == null and routes.request_is_current(request) and leisure < LEISURE_SEEK_THRESHOLD:
				await _plan_park_trip(request, start)
			if _visit == null and routes.request_is_current(request) and _wants_to_visit_neighbor():
				_arrival_activity = Activity.VISIT_NEIGHBOR
				var visit := await routes.find_random_visit(start, color, home_building, transport_preferences, maxi(0, money), request)
				if routes.request_is_current(request):
					_visit = visit


func _resolve_route_request(request: Routes.RouteRequest, from_home := false) -> void:
	var movement := Movement.EXITING if from_home else Movement.TRAVELING
	if _movement != movement or _route_revision == routes.revision:
		return
	var start := Routes.access_point(home_building) if from_home else global_position
	await _plan_route(request, start)
	if not routes.request_is_current(request) or _movement != movement:
		return
	var preserve_block := _replan_cooldown > 0.0 and _visit != null and _blocked_time > 0.0
	var blocked_time := _blocked_time
	var blocked_distance := _blocked_distance
	var blocked_target := _blocked_target
	var detour_side := _detour_side
	_waypoint = 0
	if preserve_block:
		# Replanificar no debe borrar la antigüedad ni romper la simetría del rodeo.
		_blocked_time = blocked_time
		_blocked_distance = blocked_distance
		_blocked_target = blocked_target
		_detour_side = detour_side
		_replan_cooldown = PEDESTRIAN_REPLAN_COOLDOWN
		routes.set_pedestrian_priority(get_instance_id(), _blocked_time)
	if _visit != null:
		if _visit.commute_leg and _visit.preferred_fare >= 0:
			if _visit.preferred_fare > maxi(0, money) and _prepaid_line == 0:
				_afforded_transport_today = false
		elif _arrival_activity != Activity.PARK:
			await _check_transport_affordability(start, request)
	if not routes.request_is_current(request) or _movement != movement:
		return
	_route_revision = routes.revision
	_service_retry_remaining = 0.0
	if _visit == null:
		_service_retry_remaining = SERVICE_RETRY_DELAY
		if from_home:
			# Escalona los reintentos de quienes se quedaron en casa tras el mismo pico.
			var phase := float(get_instance_id() % 101) / 100.0
			_service_retry_remaining = HOME_SERVICE_RETRY_MIN + phase * HOME_SERVICE_RETRY_SPREAD
	else:
		routes.record_shared_visit(_visit, _arrival_activity in [Activity.BUY_FOOD, Activity.VISIT_NEIGHBOR, Activity.RETURN_HOME])


func _food_price() -> int:
	return indexed_price.call(FOOD_PRICE) if indexed_price.is_valid() else FOOD_PRICE


func _plan_governor_food_trip(request: Routes.RouteRequest, start: Vector2) -> void:
	var house: Polygon2D = governor_house.call()
	_release_service()
	_trip_day = _day
	_arrival_activity = Activity.BUY_FOOD
	var visit: Routes.Visit
	if governor_food_cargo > 0:
		visit = await routes.find_requested_visit(start, house, transport_preferences, -1, request)
	elif house.food_stock < GOVERNOR_RESTOCK_THRESHOLD:
		visit = await routes.reserve_shopping_visit(start, house, transport_preferences,
			-1, request, FOOD_PURCHASE_UNITS)
	if not routes.request_is_current(request):
		return
	_visit = visit
	if visit != null:
		_service = visit.service
	elif governor_food_cargo == 0:
		governor_food_errand = false
		_activity = Activity.RENT_HOME


func _eat_from_family_stock() -> void:
	if not _ate_today and family != null and family.food_stock > 0:
		_ate_today = true
		family.food_stock -= 1


func _can_shop_for_family() -> bool:
	return family != null and family.food_stock < FOOD_RESTOCK_THRESHOLD \
		and family.shopper_id in [0, get_instance_id()]


func _plan_food_trip(request: Routes.RouteRequest, start: Vector2) -> void:
	if not _can_shop_for_family():
		return
	family.shopper_id = get_instance_id()
	var visit := await routes.reserve_shopping_visit(start, home_building, transport_preferences,
		maxi(0, money), request, FOOD_PURCHASE_UNITS)
	if not routes.request_is_current(request):
		return
	_visit = visit
	if _visit != null:
		_service = _visit.service
		_arrival_activity = Activity.BUY_FOOD
	else:
		_release_family_shopping()


func _plan_park_trip(request: Routes.RouteRequest, start: Vector2) -> void:
	var visit := await routes.find_park_visit(start, request)
	if not routes.request_is_current(request):
		return
	_visit = visit
	if _visit != null:
		_arrival_activity = Activity.PARK


func _work_departure_hour(start_minute: Variant = null) -> float:
	if start_minute == null:
		start_minute = work_start_minute()
	if _work_shift >= 0:
		var lead := 30.0
		if _work_commute != null:
			lead = _work_commute.travel_time * MINUTES_PER_SECOND + 10.0
		return maxf(0.0, (start_minute - lead) / 60.0)
	if start_minute >= 0:
		return float(start_minute) / 60.0
	return JOB_SEARCH_START_HOUR


func _work_shift_crosses_midnight() -> bool:
	return _work_shift >= 0 and work_start_minute() + WORK_SHIFT_MINUTES > MINUTES_PER_DAY


func _work_shift_elapsed() -> float:
	var minute := _hour_now() * 60.0 if current_hour.is_valid() else 0.0
	return (_day - _trip_day) * MINUTES_PER_DAY + minute - work_start_minute()


func _plan_work_trip(request: Routes.RouteRequest, start: Vector2) -> void:
	var visit: Routes.Visit
	if _workplace != null:
		if _work_commute != null and start == _work_commute.origin \
				and _work_commute.return_visit.building == home_building \
				and (_has_current_commute() or (routes.commute_leg_is_passable(_work_commute) \
				and routes.commute_leg_is_passable(_work_commute.return_visit))) and _can_pay_commute():
			visit = _work_commute.for_commute(_workplace.employment_service())
		else:
			visit = await routes.plan_workplace_visit(start, _workplace, home_building,
					transport_preferences, maxi(0, money), request)
			if visit != null and routes.request_is_current(request) and start == Routes.access_point(home_building):
				_store_commute(visit)
	else:
		visit = await routes.find_job_visit(start, home_building, transport_preferences,
			maxi(0, money), request)
	if not routes.request_is_current(request):
		return
	_visit = visit
	if _visit != null:
		_service = _visit.service
		if _workplace != _visit.building:
			_set_workplace(_visit.building)
			if _workplace != _visit.building:
				_service = null
				_visit = null
				return
			_last_job_review_day = _day
			if start == Routes.access_point(home_building):
				_store_commute(_visit)
				_visit = _work_commute.for_commute(_service)


func _set_workplace(building: Polygon2D, finishing_shift := false, preferred_shift := -1,
		restore_excess := false) -> void:
	if _workplace == building or (building != null and not can_work() and not finishing_shift):
		return
	var shift := -1
	if building != null:
		shift = building.employment_service().assign_job(get_instance_id(), preferred_shift, restore_excess)
		if shift < 0:
			return
	if is_instance_valid(_workplace):
		_workplace.employment_service().release_job(get_instance_id())
	rest_job_changed = true
	if building == null:
		rest_weekdays.clear()
	_workplace = building
	_work_shift = shift if building != null and building.has_scheduled_work() else -1
	_work_commute = null
	_refresh_home_wake()


func restore_workplace(building: Polygon2D, motion: Variant, preferred_shift := -1) -> void:
	var working := saved_shift_in_progress(motion)
	_legacy_police_shift = preferred_shift < 0 and working and building is PoliceStation
	_legacy_business_commute = preferred_shift < 0 and not working and not (building is PoliceStation)
	if _legacy_police_shift:
		var minute := floori(_hour_now() * 60.0)
		preferred_shift = posmod(minute - int(building.work_shift_start(0)), MINUTES_PER_DAY) / WORK_SHIFT_MINUTES
	var governor_restore: bool = governor_house.is_valid() and building == governor_house.call()
	if governor_restore and preferred_shift < 0:
		preferred_shift = 0
	var prison_shift := building is Prison and working
	_set_workplace(building, not is_work_banned() and age >= minimum_working_age and is_retired() and working,
		preferred_shift, governor_restore or prison_shift)


static func saved_shift_in_progress(motion: Variant) -> bool:
	if not motion is Dictionary or motion.get("service") != true or motion.has("visit") \
			or motion.get("arrival_activity") != Activity.WORK:
		return false
	var waiting: Variant = motion.get("wait")
	return motion.get("funeral_trip", false) == true or ((waiting is float or waiting is int) and waiting > 0)


func release_excess_job(building: Polygon2D) -> void:
	if _workplace == building and building.employment_service().job_exceeds_capacity(get_instance_id()):
		_set_workplace(null)
		_cancel_work_trip()


func release_excess_job_after_shift(building: Polygon2D) -> void:
	if _arrival_activity == Activity.WORK and _service != null and _saved_wait_remaining(_wait_remaining) > 0.0:
		return
	release_excess_job(building)


func _check_transport_affordability(start: Vector2, request: Routes.RouteRequest) -> void:
	if not _afforded_transport_today or _visit == null:
		return
	var budget := maxi(0, money)
	if budget >= Routes.TramLine.MAX_FARE:
		return
	var unrestricted := await routes.find_requested_visit(
		start, _visit.building, transport_preferences, Routes.TramLine.MAX_FARE, request
	)
	if routes.request_is_current(request) and unrestricted != null and unrestricted.tram != null and unrestricted.tram.fare > budget \
			and unrestricted.tram.line_number != _prepaid_line:
		_afforded_transport_today = false


func _complete_arrival() -> void:
	_release_door_access()
	_last_boarded_line = 0
	_prepaid_line = 0
	if _arrival_activity == Activity.SLEEP_HOME:
		if _work_is_due():
			_activity = Activity.WORK
			_arrival_activity = Activity.WORK
		else:
			_start_sleep()
		return
	if _arrival_activity == Activity.RETURN_HOME:
		if not can_work():
			_pay_rent_if_due()
		if energy <= ENERGY_SEEK_THRESHOLD and not _work_is_due():
			_start_sleep()
			return
		_activity = _daytime_activity()
		if _finished_daily_activities() and leisure >= LEISURE_SEEK_THRESHOLD:
			_wait_at_home()
		return
	if _arrival_activity == Activity.REST_HOME:
		if energy <= ENERGY_SEEK_THRESHOLD and not _work_is_due():
			_start_sleep()
		else:
			_activity = _daytime_activity()
			_wait_at_home()
		return
	if governor_food_errand and governor_food_cargo > 0 and _door_building == governor_house.call():
		_door_building.food_stock += governor_food_cargo
		governor_food_cargo = 0
		governor_food_errand = false
		_activity = Activity.RENT_HOME
		return
	if not governor_food_errand and _trip_day != _day and not (_arrival_activity == Activity.WORK and _work_shift_crosses_midnight()
			and _trip_day == _day - 1):
		return

	match _arrival_activity:
		Activity.WORK:
			_wait_remaining = WORK_DURATION
			if _work_shift >= 0:
				_wait_remaining = maxf(0.0, (WORK_SHIFT_MINUTES - _work_shift_elapsed()) / MINUTES_PER_SECOND)
				if _wait_remaining <= 0.0:
					_worked_today = _trip_day == _day
					_activity = Activity.RENT_HOME
					_release_service()
					return
			_schedule_timed_wait()
		Activity.RENT_HOME:
			_pay_rent_if_due()
			if energy <= ENERGY_SEEK_THRESHOLD and not _work_is_due():
				_start_sleep()
			else:
				_activity = Activity.FREE_TIME
		Activity.BUY_FOOD:
			_wait_remaining = PURCHASE_DURATION
			_schedule_timed_wait()
		Activity.VISIT_NEIGHBOR:
			_visited_neighbor_today = true
			_wait_remaining = VISIT_DURATION
			_activity = Activity.RETURN_HOME
			_schedule_timed_wait()


func _complete_service() -> void:
	match _arrival_activity:
		Activity.WORK:
			shift_completed.emit(_door_building)
			_worked_today = _work_shift < 0 or _trip_day == _day
			_activity = Activity.FREE_TIME if governor_food_errand else Activity.RENT_HOME
			if is_retired():
				_set_workplace(null)
		Activity.BUY_FOOD:
			if governor_food_errand:
				if buy_governor_food.call(_door_building, get_instance_id(), _food_price() * FOOD_PURCHASE_UNITS):
					governor_food_cargo = FOOD_PURCHASE_UNITS
				else:
					governor_food_errand = false
					_activity = Activity.RENT_HOME
				_release_service()
				return
			var unit_price := _food_price()
			var price := unit_price * FOOD_PURCHASE_UNITS
			if _can_shop_for_family() and _door_building.try_sell_food(FOOD_PURCHASE_UNITS, price, get_instance_id()):
				var subsidy := 0
				if food_subsidy_per_unit.is_valid():
					subsidy = int(food_subsidy_per_unit.call(unit_price)) * FOOD_PURCHASE_UNITS
				money -= price - subsidy
				family.food_stock += FOOD_PURCHASE_UNITS
				if subsidy > 0:
					food_subsidy_paid.emit(subsidy)
			_activity = Activity.RETURN_HOME
	_release_service()


func _release_service() -> void:
	_release_family_shopping()
	if _service != null:
		_service.release(get_instance_id())
		_service = null


func _release_family_shopping() -> void:
	if family != null and family.shopper_id == get_instance_id():
		family.shopper_id = 0


func _release_tram_wait() -> void:
	_release_tram_access()
	if _movement == Movement.WAITING_FOR_TRAM and _visit != null and is_instance_valid(_visit.tram):
		_visit.tram.remove_waiting_passenger(_visit.boarding_stop, _visit.alighting_stop, get_instance_id())


func _release_tram_seat() -> void:
	_release_tram_access()
	if is_instance_valid(_tram):
		_tram.alight(get_instance_id())
	_tram = null


func _exit_tree() -> void:
	_exiting_tree = true
	if _schedule_movement.is_valid():
		_schedule_movement.call(self, false, false)
	_visual_index_cell = Rect2()
	if cancel_wait.is_valid():
		if cancel_wait.call(self):
			_set_movement_processing(true)
	_cancel_route_request()
	_set_workplace(null)
	_release_service()
	_release_tram_wait()
	_release_tram_seat()
	_release_tram_access()
	_release_door_access()
	_clear_park_state()
	if routes != null:
		routes.pedestrian_view.remove(self)
		routes.update_pedestrian(get_instance_id(), Vector2.INF)


func _cancel_route_request() -> void:
	_release_door_access()
	_release_tram_access()
	if _service == null:
		_release_family_shopping()
	if routes != null:
		routes.cancel_route_request(get_instance_id())


func _release_door_access() -> void:
	_clear_exit_reservation()
	if routes != null:
		routes.release_door_access(get_instance_id())
	_door_slot = -1
	_door_slot_building = null
	_door_slot_reached = false


func _clear_exit_reservation() -> void:
	if not _exit_reservation.is_finite():
		return
	_exit_reservation = Vector2.INF
	_sync_pedestrian()


func _release_tram_access() -> void:
	if is_instance_valid(_tram_access_line):
		_tram_access_line.release_boarding_access(get_instance_id())
	_tram_access_line = null


func _preferred_slot(count: int) -> int:
	return posmod(save_id.hash(), count)


func _lane_target(target: Vector2, segment_start: Vector2) -> Vector2:
	if not _lane_initialized:
		var lane := posmod(save_id.hash(), LANE_OFFSET_COUNT) - (LANE_OFFSET_COUNT - 1) / 2
		_lane_offset = float(lane) * LANE_OFFSET_STEP
		_lane_initialized = true
	if _visit == null or _waypoint >= _visit.points.size() - 1 \
			or is_zero_approx(_lane_offset) or segment_start == target:
		return target
	var geometry_revision := routes.geometry_revision()
	if geometry_revision != _lane_geometry_revision or segment_start != _lane_geometry_start \
			or target != _lane_geometry_target:
		var direction := segment_start.direction_to(target)
		var adjusted := target + Vector2(-direction.y, direction.x) * _lane_offset
		_lane_adjusted_target = adjusted if routes.pedestrian_detour_is_clear(segment_start, adjusted, target) else Vector2.INF
		_lane_geometry_revision = geometry_revision
		_lane_geometry_start = segment_start
		_lane_geometry_target = target
	if _lane_adjusted_target.is_finite():
		_lane_geometry_check = true
		return _lane_adjusted_target
	return target


func _is_final_door_waypoint() -> bool:
	return _visit != null and _visit.tram == null and not _visit.points.is_empty() \
		and _waypoint == _visit.points.size() - 1 and is_instance_valid(_visit.building) \
		and _visit.building.has_node("Entrance") \
		and _visit.points.point_at(_waypoint) == Routes.access_point(_visit.building)


func _travel_target() -> Vector2:
	var target := _visit.points.point_at(_waypoint)
	var final_waypoint := _waypoint == _visit.points.size() - 1
	if _is_final_door_waypoint():
		_release_tram_access()
		var distance := global_position.distance_to(target)
		if distance > Routes.DOOR_SLOT_DISTANCE:
			if _door_slot_building != null:
				_release_door_access()
			return target
		if _door_slot_building != _visit.building:
			_release_door_access()
			_door_slot_building = _visit.building
		if _door_slot < 0:
			_door_slot = routes.request_door_slot(get_instance_id(), _visit.building,
				_preferred_slot(Routes.DOOR_SLOT_SEARCH_COUNT), global_position, _blocked_time)
			_door_slot_reached = false
		if _door_slot >= 0 and not _door_slot_reached:
			var slot_position := routes.door_slot_position(_visit.building, _door_slot)
			if global_position.distance_to(slot_position) > DOOR_SLOT_REACHED_DISTANCE:
				return slot_position
			_door_slot_reached = true
		# Sin ranura, _step_to_travel_target espera antes de mover o consumir el waypoint.
		return target
	if _door_slot_building != null:
		_release_door_access()
	if _visit.tram == null or not final_waypoint \
			or global_position.distance_squared_to(target) > TRAM_APPROACH_DISTANCE * TRAM_APPROACH_DISTANCE:
		_release_tram_access()
		return target
	var access := _visit.tram.boarding_access_point(get_instance_id(), _visit.boarding_stop, _visit.alighting_stop,
		_preferred_slot(3), global_position, routes.pedestrian_crowding)
	if access.is_finite():
		_tram_access_line = _visit.tram
		return access
	return target


func _near_arrival_door(target: Vector2) -> bool:
	return _is_final_door_waypoint() and target == _visit.points.point_at(_waypoint) \
		and global_position.distance_squared_to(target) <= Routes.DOOR_SLOT_DISTANCE * Routes.DOOR_SLOT_DISTANCE


func _waiting_for_door_slot() -> bool:
	return _is_final_door_waypoint() and _door_slot < 0 and _door_slot_building == _visit.building \
		and global_position.distance_to(_visit.points.point_at(_waypoint)) <= Routes.DOOR_SLOT_DISTANCE


func _step_to_travel_target(target: Vector2, distance: float, duration: float, speed := 0.0) -> bool:
	if _waiting_for_door_slot():
		var access := _visit.points.point_at(_waypoint)
		var wait_speed := speed if speed > 0.0 else routes.walking_speed(global_position)
		var wait_time := distance / maxf(0.001, wait_speed)
		_record_pedestrian_block(access, wait_time)
		return false
	var near_door := _near_arrival_door(target)
	var crossing := false
	if near_door and _door_slot_reached:
		crossing = routes.door_crossing_allowed(get_instance_id(), _visit.building, _blocked_time,
			visible and global_position.distance_to(target) <= RADIUS)
		if not crossing:
			if _door_slot >= 0 and global_position.distance_to(routes.door_slot_position(_visit.building, _door_slot)) > DOOR_SLOT_REACHED_DISTANCE:
				_door_slot_reached = false
			_record_pedestrian_block(target, duration)
			return false
	var near_tram := _visit.tram != null and _waypoint == _visit.points.size() - 1 \
			and global_position.distance_squared_to(target) <= TRAM_APPROACH_DISTANCE * TRAM_APPROACH_DISTANCE
	var platform_access := near_tram and target != _visit.points.last()
	var spacing_delay := ACCESS_SPACING_DELAY if near_door or near_tram else PEDESTRIAN_SPACING_DELAY
	var previous_distance := global_position.distance_to(target)
	if not _step_toward(target, distance, duration, spacing_delay, speed):
		if crossing and (global_position.distance_to(target) >= previous_distance or _detour_point.is_finite()):
			# Si el rodeo alejó al habitante de la ranura, debe volver a ella antes de reintentar.
			_door_slot_reached = false
			routes.release_door_crossing(get_instance_id(), _visit.building)
		_request_replan_after_block()
		return false
	if _visit.tram == null and _waypoint == _visit.points.size() - 1 and _door_slot >= 0 \
			and target == routes.door_slot_position(_visit.building, _door_slot):
		# La ranura es una espera, no el final de la ruta: después viene el acceso lógico.
		_door_slot_reached = true
		return false
	# Si hizo falta seguir hasta el punto de la ruta, vuelve a comprobar el acceso lateral.
	return not near_tram or platform_access or _travel_target() == target


func _request_replan_after_block() -> void:
	if _replan_cooldown > 0.0 or _blocked_time < PEDESTRIAN_REPLAN_DELAY or _visit == null \
			or _visit.tram != null or _crossing_border or _inbound or is_leaving_city() \
			or _waypoint >= _visit.points.size() - 1:
		return
	_route_revision = -1
	_replan_cooldown = PEDESTRIAN_REPLAN_COOLDOWN
	_release_door_access()
	_release_tram_access()


func _reset_pedestrian_detour() -> void:
	_blocked_target = Vector2.INF
	_blocked_distance = INF
	_blocked_time = 0.0
	_detour_side = 0.0
	_detour_point = Vector2.INF
	if routes != null:
		routes.set_pedestrian_priority(get_instance_id(), 0.0)


func _step_toward(target: Vector2, distance: float, duration: float,
		spacing_delay := PEDESTRIAN_SPACING_DELAY, speed := 0.0) -> bool:
	var start := global_position
	var geometry := routes if _security_routes == null else _security_routes
	var raw_target := target
	if _visit != null and _waypoint < _visit.points.size():
		raw_target = _visit.points.point_at(_waypoint)
	var direct := start.move_toward(target, distance)
	if direct == start:
		if start == target:
			_reset_pedestrian_detour()
			if target == raw_target:
				_lane_geometry_check = false
		return start == target
	if speed <= 0.0:
		speed = routes.walking_speed(start)
	var step_time := distance / speed
	var direct_clear := routes.pedestrian_step_is_clear(get_instance_id(), start, direct, 1.0, true)
	if _lane_geometry_check and not geometry.pedestrian_detour_is_clear(start, direct, target):
		# La posición desviada no debe seguir una transición inválida: se recalcula desde aquí.
		_lane_geometry_check = false
		_route_revision = -1
		return false
	var half := start.move_toward(target, distance * 0.5)
	if not direct_clear:
		# Antes de reducir la separación, intenta avanzar menos sin invadir al vecino.
		if half != start and half != direct \
				and routes.pedestrian_step_is_clear(get_instance_id(), start, half, 1.0, true) \
				and geometry.pedestrian_detour_is_clear(start, half, target):
			_walk_to(half, duration * 0.5)
			return false
		_record_pedestrian_block(target, step_time)
		if _relaxed_pedestrian_step_is_clear(start, direct, spacing_delay):
			direct_clear = _lane_geometry_check or geometry.pedestrian_detour_is_clear(start, direct, target)
			_detour_point = Vector2.INF
		elif half != start and half != direct \
				and _relaxed_pedestrian_step_is_clear(start, half, spacing_delay) \
				and geometry.pedestrian_detour_is_clear(start, half, target):
			_walk_to(half, duration * 0.5)
			return false
	if _blocked_target == target and _detour_point.is_finite():
		var next := start.move_toward(_detour_point, distance)
		var next_clear := routes.pedestrian_step_is_clear(get_instance_id(), start, next, 1.0, true)
		if not next_clear:
			next_clear = _relaxed_pedestrian_step_is_clear(start, next, spacing_delay)
		if geometry.pedestrian_detour_is_clear(start, _detour_point, target) and next_clear:
			var next_duration := minf(step_time, start.distance_to(_detour_point) / maxf(0.001, speed))
			_walk_to(next, next_duration)
			if next == _detour_point:
				_detour_point = Vector2.INF
			return false
		_detour_point = Vector2.INF
	if direct_clear:
		_walk_to(direct, duration)
		if direct == target:
			_reset_pedestrian_detour()
			if target == raw_target:
				_lane_geometry_check = false
		return direct == target

	var heading := start.direction_to(target)
	var preferred_side := _detour_side if _detour_side != 0.0 else 1.0
	# La segunda pasada cambia la separación, pero conserva la geometría de los cuatro desvíos.
	var walkable_detours := 0
	for relaxed in [false, true]:
		if relaxed and _blocked_time < spacing_delay:
			continue
		var detour_bit := 1
		for side: float in [preferred_side, -preferred_side]:
			for angle: float in [PI / 4.0, PI / 2.0]:
				var candidate_bit := detour_bit
				detour_bit <<= 1
				if relaxed and (walkable_detours & candidate_bit) == 0:
					continue
				var heading_to_side := heading.rotated(angle * side)
				var alternate := start + heading_to_side * distance
				if not relaxed:
					if not geometry.pedestrian_detour_is_clear(start, alternate, target):
						continue
					walkable_detours |= candidate_bit
				var alternate_clear := _relaxed_pedestrian_step_is_clear(start, alternate, spacing_delay) \
					if relaxed else routes.pedestrian_step_is_clear(get_instance_id(), start, alternate, 1.0, true)
				if not alternate_clear:
					continue
				_detour_side = side
				if _blocked_time >= PEDESTRIAN_DETOUR_DELAY:
					var recovery := start + heading_to_side * maxf(RADIUS * 2.0, distance)
					var recovery_clear := _relaxed_pedestrian_step_is_clear(start, recovery, spacing_delay) \
						if relaxed else routes.pedestrian_step_is_clear(get_instance_id(), start, recovery, 1.0, true)
					if geometry.pedestrian_detour_is_clear(start, recovery, target) and recovery_clear:
						_detour_point = recovery
				_walk_to(alternate, step_time)
				return false
	# Ceder hacia atrás permite que se vacíe el cuello en vez de bloquearlo entre todos.
	if _blocked_time >= PEDESTRIAN_YIELD_DELAY:
		for angle: float in [PI, PI * 0.75, -PI * 0.75]:
			var recovery := start + heading.rotated(angle) * maxf(RADIUS * 2.0, distance * 3.0)
			if not geometry.pedestrian_detour_is_clear(start, recovery, target):
				continue
			var yield_clear := routes.pedestrian_step_is_clear(get_instance_id(), start, recovery, 1.0, true)
			if not yield_clear:
				yield_clear = _relaxed_pedestrian_step_is_clear(start, recovery, spacing_delay)
			if not yield_clear:
				continue
			_detour_point = recovery
			_replan_cooldown = maxf(_replan_cooldown, 2.0)
			_walk_to(start.move_toward(recovery, distance), step_time)
			return false
	# Si la multitud cierra todos los pasos cortos, abre un rodeo antes de replanificar.
	if _blocked_time >= PEDESTRIAN_REPLAN_DELAY:
		for side: float in [preferred_side, -preferred_side]:
			for angle: float in [PI / 4.0, PI / 2.0]:
				for radius: float in [RADIUS * 3.0, RADIUS * 5.0]:
					var candidate := start + heading.rotated(angle * side) * radius
					if not geometry.pedestrian_detour_is_clear(start, candidate, target):
						continue
					var wide_clear := routes.pedestrian_step_is_clear(get_instance_id(), start, candidate, 1.0, true)
					if not wide_clear:
						wide_clear = _relaxed_pedestrian_step_is_clear(start, candidate, spacing_delay)
					if not wide_clear:
						continue
					_detour_side = side
					_detour_point = candidate
					_replan_cooldown = PEDESTRIAN_REPLAN_COOLDOWN
					_walk_to(start.move_toward(candidate, distance), step_time)
					return false
	return false


func _relaxed_pedestrian_step_is_clear(start: Vector2, end: Vector2, delay: float,
		priority_override := INF) -> bool:
	return _blocked_time >= delay \
		and routes.pedestrian_step_is_clear(get_instance_id(), start, end, RELAXED_SPACING_FACTOR, true, priority_override)


func _record_pedestrian_block(target: Vector2, delta: float) -> void:
	_blocked_this_step = true
	var distance := global_position.distance_to(target)
	# Cambiar de carril o de ranura no borra la espera; solo el progreso real la reinicia.
	if target != _blocked_target:
		_blocked_target = target
		_blocked_distance = distance
		_detour_point = Vector2.INF
	elif distance <= _blocked_distance - RADIUS:
		_blocked_distance = distance
		_blocked_time = 0.0
	_blocked_time += delta
	routes.set_pedestrian_priority(get_instance_id(), _blocked_time)


func _finish_pedestrian_step(_delta: float) -> void:
	if not _blocked_this_step and not _blocked_target.is_finite():
		return
	if not _blocked_this_step and _blocked_target.is_finite():
		_reset_pedestrian_detour()
	_blocked_this_step = false


func _walk_to(target: Vector2, duration: float) -> void:
	if duration > 0.0:
		walked.emit(global_position.lerp(target, 0.5), duration)
	global_position = target


func visual_appearance() -> Color:
	# A partir de la fila 8, las figuras del andén y del vagón usan una pose fija.
	return Color(age, _visual_facing + 8, int(sex) * 4, visual_uniform_variant())


func assign_sex(value: Sex) -> void:
	sex = value
	full_name = _random_full_name()


func _random_full_name() -> String:
	var names := WOMEN_NAMES if sex == Sex.WOMAN else MEN_NAMES
	return "%s %s" % [
		names[_identity_rng.randi_range(0, names.size() - 1)],
		SURNAMES[_identity_rng.randi_range(0, SURNAMES.size() - 1)],
	]


func restore_identity(state: Dictionary) -> void:
	if state.has("sex"):
		sex = int(state.sex) as Sex
	elif state.has("full_name"):
		var given_name: String = state.full_name.get_slice(" ", 0)
		if given_name in WOMEN_NAMES:
			sex = Sex.WOMAN
		elif given_name in MEN_NAMES:
			sex = Sex.MAN
		else:
			sex = posmod(String(state.full_name).hash(), 2) as Sex
	if state.has("full_name"):
		full_name = state.full_name
	elif state.has("sex"):
		full_name = _random_full_name()


func visual_uniform_variant() -> int:
	if duty_workplace() is PoliceStation:
		return 1
	return 2 if is_leaving_city() else 0


func save_progress(indices: Dictionary, route_ids: Dictionary) -> Dictionary:
	var state := {
		"slot": home_slot,
		"id": save_id,
		"age": age,
		"health": health,
		"age_limit_day": age_limit_day,
		"sex": int(sex),
		"origin": int(origin),
		"full_name": full_name,
		"walking": transport_preferences.walking, "tram": transport_preferences.tram,
		"activity": _activity, "birth": _birth_day, "ate": _ate_today,
		"motion": save_motion(indices, route_ids), "leaving_city": _leaving_city,
		"balance_before_joining_family": _balance_before_joining_family,
		"workplace": indices.get(_workplace, -1),
		"last_job_review_day": _last_job_review_day,
		"afforded_rent": _afforded_rent_today, "afforded_transport": _afforded_transport_today,
		"worked": _worked_today, "visited": _visited_neighbor_today,
		"neighbor_visit_decision": _neighbor_visit_decision,
		"energy": energy, "sleeping": _sleeping, "waiting_at_home": _waiting_at_home,
		"prepaid_line": _prepaid_line,
		"leisure": leisure,
	}
	if _activity == Activity.PARK and is_instance_valid(_park_module):
		state["park_offset"] = [_park_offset.x, _park_offset.y]
		state["park_position"] = [_park_module.global_position.x, _park_module.global_position.y]
	if _work_shift >= 0:
		state["work_shift"] = _work_shift
	if not rest_weekdays.is_empty():
		state["rest_weekdays"] = rest_weekdays.duplicate()
	if rest_job_changed:
		state["rest_job_changed"] = true
	if rest_skip_day == _day:
		state["rest_skip_day"] = rest_skip_day
	if rest_pay_end >= 0:
		var employer: int = indices.get(rest_pay_workplace, -1) if is_instance_valid(rest_pay_workplace) else -1
		state["rest_pay"] = {
			"end": rest_pay_end, "workplace": employer,
			"fallback": rest_pay_fallback, "kind": rest_pay_kind,
		}
	if governor_food_errand:
		state["governor_food_cargo"] = governor_food_cargo
	if criminal_profile != null:
		state["criminal_profile"] = criminal_profile.save_state()
	if crime_wellbeing_loss > 0.0:
		state["crime_wellbeing_loss"] = crime_wellbeing_loss
		state["last_crime_impact_day"] = last_crime_impact_day
	if _has_current_commute():
		var saves := get_node("/root/SaveGames")
		state["commute"] = {
			"outbound": _work_commute.save_route(saves, route_ids),
			"inbound": _work_commute.return_visit.save_route(saves, route_ids),
		}
	return state


func restore_commute(state: Dictionary, trams: Dictionary, restored_paths: Dictionary) -> void:
	if not is_instance_valid(_workplace):
		return
	var saves := get_node("/root/SaveGames")
	var outbound := Routes.Visit.restore_route(saves, state.outbound, Routes.access_point(home_building), _workplace, trams, restored_paths)
	var inbound := Routes.Visit.restore_route(saves, state.inbound, Routes.access_point(_workplace), home_building, trams, restored_paths)
	if routes.commute_leg_is_current(outbound, routes.revision, transport_preferences) \
			and routes.commute_leg_is_current(inbound, routes.revision, transport_preferences):
		outbound.return_visit = inbound
		_store_commute(outbound)
		routes.remember_visit_approaches(outbound)
		routes.remember_visit_approaches(inbound)


func save_motion(indices: Dictionary, route_ids: Dictionary) -> Dictionary:
	var save_games := get_node("/root/SaveGames")
	var waiting := _saved_wait_remaining(_wait_remaining)
	var motion := {
		"position": save_games.vector_data(global_position), "visible": visible,
		"movement": _movement, "door": indices[_door_building],
		"arrival_activity": _arrival_activity, "trip_day": _trip_day,
		"wait": waiting,
		"retry": maxf(0.0, _service_retry_remaining),
		"service": _service != null, "route_current": _route_revision == routes.revision,
	}
	if _funeral_trip:
		motion["funeral_trip"] = true
	if _crossing_border:
		motion["crossing_border"] = true
	if _service != null:
		var reserved_food := _service.food_reserved_by(get_instance_id())
		if reserved_food > 0:
			motion["reserved_food"] = reserved_food
	if _blocked_time > 0.0:
		motion["pedestrian_block"] = {
			"target": save_games.vector_data(_blocked_target),
			"distance": _blocked_distance, "time": _blocked_time,
		}
	if _visit != null and _walk_segment_start.is_finite():
		motion["walk_segment_start"] = save_games.vector_data(_walk_segment_start)
	if _departure_blocked_time > 0.0:
		motion["departure_block"] = {
			"position": save_games.vector_data(_departure_progress_position),
			"time": _departure_blocked_time,
		}
	if _visit != null:
		var destination: int = indices.get(_visit.building, -1)
		var trip := {
			"destination": destination,
			"points": save_games.route_points_ref(_visit.points, route_ids),
			"waypoint": mini(_waypoint, _visit.points.size()),
		}
		if destination == -1 and _arrival_activity == Activity.PARK:
			trip["park_position"] = save_games.vector_data(_visit.building.position)
		if _visit.tram != null:
			trip["line"] = _visit.tram.line_number
			trip["boarding"] = _visit.boarding_stop
			trip["alighting"] = _visit.alighting_stop
			trip["after_tram"] = save_games.route_points_ref(_visit.after_tram, route_ids)
		motion["visit"] = trip
	if _movement == Movement.WAITING_FOR_TRAM and _visit != null and is_instance_valid(_visit.tram):
		motion["tram_queue_ticket"] = _visit.tram.waiting_ticket(
			_visit.boarding_stop, _visit.alighting_stop, get_instance_id())
	if _movement == Movement.RIDING_TRAM:
		motion["ride"] = {
			"line": _tram.line_number, "alighting": _alighting_stop,
			"train": _tram.passenger_train_index(get_instance_id()),
		}
	return motion


func restore_motion(motion: Dictionary, buildings: Array, trams: Dictionary, restored_paths: Dictionary,
		parks: Array = []) -> void:
	var save_games := get_node("/root/SaveGames")
	var restore_route_current: bool = motion.route_current
	_replan_cooldown = 0.0
	_crossing_border = motion.get("crossing_border", false)
	global_position = save_games.read_vector(motion.position)
	reset_physics_interpolation()
	_door_building = buildings[int(motion.door)]
	if _waiting_at_home and not _is_inside_home():
		# El registro previo suele crear una espera provisional antes de restaurar la posición.
		_waiting_at_home = false
		if cancel_wait.is_valid():
			cancel_wait.call(self)
		_set_movement_processing(true)
	_arrival_activity = int(motion.arrival_activity) as Activity
	_trip_day = int(motion.trip_day)
	_wait_remaining = float(motion.wait)
	if _legacy_police_shift and _work_shift >= 0:
		var before_dawn := _work_shift_crosses_midnight() and _hour_now() < 6.0
		_trip_day = _day - int(before_dawn)
		_wait_remaining = maxf(0.0, (WORK_SHIFT_MINUTES - _work_shift_elapsed()) / MINUTES_PER_SECOND)
	_legacy_police_shift = false
	_service_retry_remaining = float(motion.retry)
	if motion.has("visit"):
		var trip: Dictionary = motion.visit
		var destination: Polygon2D = null
		if trip.has("park_position"):
			var park_position: Vector2 = save_games.read_vector(trip.park_position)
			for park in parks:
				if park.position.is_equal_approx(park_position):
					destination = park
					break
		else:
			destination = buildings[int(trip.destination)]
		if destination == null:
			_visit = null
			_activity = Activity.RETURN_HOME
			_arrival_activity = Activity.RETURN_HOME
			_route_revision = -1
			restore_route_current = false
		else:
			_visit = Routes.Visit.new()
			_visit.building = destination
			_visit.points = save_games.read_route_points(trip.points, restored_paths)
			_waypoint = int(trip.get("waypoint", 0))
			if trip.has("line"):
				_visit.tram = trams[int(trip.line)]
				_visit.boarding_stop = int(trip.boarding)
				_visit.alighting_stop = int(trip.alighting)
				_visit.after_tram = save_games.read_route_points(trip.after_tram, restored_paths)
	var finishing_shift := not is_work_banned() and is_retired() and age >= minimum_working_age \
		and saved_shift_in_progress(motion)
	if motion.service and (_arrival_activity != Activity.WORK or can_work() or finishing_shift):
		var destination := _visit.building if _visit != null else _door_building
		_service = destination.employment_service() if _arrival_activity == Activity.WORK else destination.get("service")
		if _arrival_activity != Activity.WORK or _workplace == null or _visit == null:
			_service.restore_place(get_instance_id(), _visit == null)
		if _visit != null:
			_visit.service = _service
		if _arrival_activity == Activity.BUY_FOOD:
			if motion.has("reserved_food"):
				_service.reserve_food(get_instance_id(), int(motion.reserved_food))
			if _can_shop_for_family():
				family.shopper_id = get_instance_id()
	if restore_route_current:
		_route_revision = routes.revision
	if is_leaving_city() and _visit == null:
		_route_revision = -1
	_tram_queue_ticket = int(motion.get("tram_queue_ticket", -1))
	_movement = int(motion.movement) as Movement
	visible = motion.visible
	if not is_leaving_city() and _activity == Activity.LEGACY_STROLL:
		_activity = Activity.REST_HOME
	if not is_leaving_city() and not _sleeping and _activity in [Activity.SLEEP_HOME, Activity.REST_HOME] \
			and _visit != null and _movement == Movement.TRAVELING and _visit.building != home_building:
		# Descarta destinos intermedios antiguos y recalcula el regreso a casa.
		_release_service()
		_visit = null
		_route_revision = -1
		_arrival_activity = _activity
	if _sleeping:
		_visit = null
		_route_revision = -1
		_arrival_activity = _activity
		hide()
	_restore_entrance_alignment()
	if _movement == Movement.PARKING:
		_movement = Movement.TRAVELING
	# El campo histórico overlap_remaining se ignora: la superposición ya no forma parte del movimiento.
	if motion.has("departure_block"):
		var departure: Dictionary = motion.departure_block
		_departure_progress_position = save_games.read_vector(departure.position)
		_departure_blocked_time = float(departure.time)
	if motion.has("pedestrian_block"):
		var block: Dictionary = motion.pedestrian_block
		_blocked_target = save_games.read_vector(block.target)
		_blocked_distance = float(block.distance)
		_blocked_time = float(block.time)
	if _movement == Movement.RIDING_TRAM:
		_tram = trams[int(motion.ride.line)]
		_alighting_stop = int(motion.ride.alighting)
		_last_boarded_line = _tram.line_number
		_prepaid_line = 0
		_tram.restore_passenger(get_instance_id(), int(motion.ride.get("train", 0)), visual_appearance(), _alighting_stop)
	# El origen del segmento conserva el objetivo del carril y evita perder la prioridad al cargar.
	var restored_walk_segment := motion.has("walk_segment_start") and _visit != null
	if restored_walk_segment:
		_walk_segment_start = save_games.read_vector(motion.walk_segment_start)
	else:
		_walk_segment_start = Vector2.INF
	_lane_offset = 0.0
	_lane_initialized = false
	# Los guardados antiguos sin origen sí vuelven a validar la transición del carril.
	_lane_geometry_check = not restored_walk_segment and _movement == Movement.TRAVELING \
		and _visit != null and not _visit.points.is_empty()
	_sync_pedestrian()
	if (not can_work() and not finishing_shift) or _legacy_business_commute:
		_cancel_work_trip()
	_legacy_business_commute = false
	if _sleeping or _waiting_at_home or (_activity == Activity.REST_HOME and _is_inside_home()):
		_refresh_home_wake()
	else:
		_schedule_timed_wait()


func _cancel_work_trip() -> void:
	if _arrival_activity == Activity.WORK:
		_cancel_route_request()
		_release_tram_wait()
		_release_service()
		if _movement == Movement.ENTERING:
			_movement = Movement.EXITING
		elif _movement == Movement.WAITING_FOR_TRAM:
			_movement = Movement.TRAVELING
		_visit = null
		_clear_service_wait()
		_route_revision = -1
		_arrival_activity = _activity


func _restore_entrance_alignment() -> void:
	# Las partidas afectadas podían guardar trayectos hacia el antiguo acceso derecho.
	if _visit != null:
		var destination := _visit.building
		var old_access := destination.to_global(Routes.ACCESS_OFFSET)
		var points := _visit.after_tram if _visit.tram != null else _visit.points
		if (not points.is_empty() and points.last().is_equal_approx(old_access)
				and not old_access.is_equal_approx(Routes.access_point(destination))):
			_route_revision = -1

	var door := home_building if _movement == Movement.PARKING else _door_building
	if Routes.access_point(door).is_equal_approx(door.to_global(Routes.ACCESS_OFFSET)):
		return
	var offset := door.to_local(global_position)
	var crossing := (_movement in [Movement.ENTERING, Movement.EXITING]
		and offset.x > 0.0 and offset.x <= Routes.ACCESS_OFFSET.x and is_zero_approx(offset.y))
	var parking := (_movement == Movement.PARKING
		and offset.x >= Routes.ACCESS_OFFSET.x and offset.x <= Routes.PARKING_OFFSET.x
		and absf(offset.y) <= absf(parking_offset_y))
	if crossing or parking:
		global_position = Routes.access_point(door, offset)
		reset_physics_interpolation()
		_move_to_access(global_position, 0.0)


func restore_progress(state: Dictionary, day: int) -> void:
	governor_food_errand = state.has("governor_food_cargo")
	governor_food_cargo = int(state.get("governor_food_cargo", 0))
	if state.has("criminal_profile"):
		criminal_profile = CriminalProfile.new()
		criminal_profile.restore_state(state.criminal_profile)
	crime_wellbeing_loss = float(state.get("crime_wellbeing_loss", 0.0))
	last_crime_impact_day = int(state.get("last_crime_impact_day", 0))
	_balance_before_joining_family = int(state.get("balance_before_joining_family", 0))
	transport_preferences = Routes.TransportPreferences.new(int(state.walking), int(state.tram))
	_day = day
	_birth_day = int(state.birth)
	origin = int(state.get("origin", Origin.UNKNOWN)) as Origin
	age = int(state.get("age", age))
	save_id = state.get("id", save_id)
	health = int(state.get("health", 100))
	age_limit_day = int(state.get("age_limit_day", 0))
	restore_identity(state)
	_activity = int(state.activity) as Activity
	_ate_today = state.ate
	_leaving_city = saved_leaving_city(state)
	_afforded_rent_today = state.get("afforded_rent", true)
	_afforded_transport_today = state.get("afforded_transport", true)
	_worked_today = state.worked
	_last_job_review_day = int(state.get("last_job_review_day", day))
	_visited_neighbor_today = state.visited
	_neighbor_visit_decision = int(state.get("neighbor_visit_decision", NeighborVisitDecision.PENDING)) as NeighborVisitDecision
	if state.has("energy"):
		energy = clampf(float(state.energy), 0.0, 100.0)
		_sleeping = state.get("sleeping", false)
	else:
		# Con estas tasas, un segundo del antiguo sueño equivale a un punto de energía.
		var legacy_remaining := clampf(float(state.get("sleep_remaining", 0.0)), 0.0, LEGACY_SLEEP_DURATION)
		var legacy_pending := clampf(float(state.get("sleep_after_stroll", 0.0)), 0.0, LEGACY_SLEEP_DURATION)
		var legacy_sleep := maxf(legacy_remaining, legacy_pending)
		energy = clampf(100.0 - legacy_sleep * ENERGY_GAIN_PER_HOUR * MINUTES_PER_SECOND / 60.0, 0.0, 100.0)
		_sleeping = legacy_remaining > 0.0
		if legacy_pending > 0.0:
			_activity = Activity.SLEEP_HOME
			_arrival_activity = Activity.SLEEP_HOME
	_waiting_at_home = state.get("waiting_at_home", false) and not _sleeping
	_prepaid_line = int(state.prepaid_line)
	leisure = float(state.get("leisure", 100.0))
	if _activity == Activity.PARK and state.has("park_position"):
		_pending_park_position = Vector2(state.park_position[0], state.park_position[1])
		var offset_data: Array = state.get("park_offset", [0.0, 0.0])
		_park_offset = Vector2(offset_data[0], offset_data[1])
	if not state.has("motion"):
		if _activity == Activity.LEGACY_STROLL:
			_activity = Activity.REST_HOME
		elif _activity == Activity.WORK and _worked_today:
			_activity = Activity.RENT_HOME
	if not can_work() and _activity == Activity.WORK:
		_activity = Activity.FREE_TIME
	if _sleeping:
		_activity = _daytime_activity()
		_arrival_activity = _activity


func resolve_park_after_load(parks: Array) -> void:
	if _pending_park_position == Vector2.INF:
		return
	for node in parks:
		if not node.has_method("try_add_occupant"):
			continue
		if node.global_position.is_equal_approx(_pending_park_position):
			if node.try_add_occupant(get_instance_id()):
				_park_module = node
				global_position = node.global_position + _park_offset
				reset_physics_interpolation()
				show()
				_sync_pedestrian()
				_set_movement_processing(false)
			else:
				# El parque está lleno; volvemos a casa.
				_activity = Activity.RETURN_HOME
				_arrival_activity = Activity.RETURN_HOME
			_pending_park_position = Vector2.INF
			return
	# No se encontró el parque; volvemos a casa.
	_activity = Activity.RETURN_HOME
	_arrival_activity = Activity.RETURN_HOME
	_pending_park_position = Vector2.INF
