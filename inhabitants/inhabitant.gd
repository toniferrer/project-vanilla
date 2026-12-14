extends Node2D

signal walked(world_position: Vector2, duration: float)
signal rent_due
signal shift_completed(workplace: Polygon2D)
signal departed

# Este script delega el cálculo de rutas en resident_routes.gd.
const Routes := preload("res://inhabitants/resident_routes.gd")
const Currency := preload("res://world/economy/currency.gd")
const ServiceQueue := preload("res://buildings/service_queue.gd")
const MAP_GROUP := &"map_inhabitants"
const MAX_INITIAL_AGE := 67
const GIVEN_NAMES := [
	"Adriana", "Alba", "Alejandro", "Álvaro", "Ana", "Andrés", "Beatriz", "Carmen",
	"Clara", "Daniel", "Diego", "Elena", "Hugo", "Inés", "Isabel", "Javier",
	"José", "Laura", "Lucía", "Manuel", "María", "Mateo", "Miguel", "Nuria",
	"Pablo", "Paula", "Raúl", "Sara", "Sergio", "Sofía", "Teresa", "Víctor",
]
const SURNAMES := [
	"Alonso", "Álvarez", "Castro", "Delgado", "Díaz", "Fernández", "García", "Gil",
	"Gómez", "González", "Hernández", "Jiménez", "López", "Martín", "Martínez",
	"Morales", "Moreno", "Muñoz", "Navarro", "Ortega", "Pérez", "Ramírez",
	"Romero", "Ruiz", "Sánchez", "Serrano", "Torres", "Vargas",
]
const RADIUS := 3.0  # Radio de ocupación en píxeles del mapa.
const WALK_PREFERENCE := 25  # De 1 a 50. Cuanto más alto, más favorece caminar.
const TRAM_PREFERENCE := 30  # De 1 a 50. Cuanto más alto, más favorece el tranvía.
const VISIT_DURATION := 5  # Segundos de visita a un vecino.
const JOB_SEARCH_START_HOUR := 7.0
const WORK_DURATION := 80.0
const JOB_REVIEW_INTERVAL_DAYS := 7
const EARLIEST_BEDTIME := 22.5
const LATEST_BEDTIME := 23.5
const NEIGHBOR_VISIT_PERCENT := 30  # Probabilidad diaria, de 0 a 100.
const HOME_DURATION := 80.0  # Segundos de sueño.
const BASE_WAGE := 5 * Currency.UNIT
const FOOD_PRICE := Currency.UNIT
const MAX_DAYS_WITHOUT_FOOD := 3
const DEPARTURE_COLOR := Color("#343840")
const PURCHASE_DURATION := 5.0
const SERVICE_RETRY_DELAY := 2.0

enum Movement { EXITING, TRAVELING, ENTERING, PARKING, WAITING_FOR_TRAM, RIDING_TRAM }
enum Activity { WORK, RENT_HOME, FREE_TIME, BUY_FOOD, VISIT_NEIGHBOR, RETURN_HOME, SLEEP_HOME, REST_HOME, LEGACY_STROLL = 8 }
enum NeighborVisitDecision { PENDING, SKIP, VISIT }

static var _identity_rng := RandomNumberGenerator.new()

var age := _identity_rng.randi_range(0, MAX_INITIAL_AGE)
var full_name := "%s %s" % [
	GIVEN_NAMES[_identity_rng.randi_range(0, GIVEN_NAMES.size() - 1)],
	SURNAMES[_identity_rng.randi_range(0, SURNAMES.size() - 1)],
]

# El generador asigna el color, el sistema de rutas y el cuadrado de origen.
var color := Color.RED
var routes: Routes
var home_building: Polygon2D  # Cuadrado al que vuelve tras cada visita.
var parking_offset_y := 0.0
var represented_by_group := false:
	set(grouped):
		if represented_by_group == grouped:
			return
		represented_by_group = grouped
		queue_redraw()
var transport_preferences := Routes.TransportPreferences.new(WALK_PREFERENCE, TRAM_PREFERENCE)
var current_hour: Callable
var indexed_price: Callable
var defer_walking: Callable
var _deferred_visit: Routes.Visit
var _resumed_physics_frame := -1
var city_exit: Vector2
const CityLaws := preload("res://laws/city_laws.gd")
var minimum_working_age := CityLaws.DEFAULT_WORKING_AGE
const ADULT_AGE := 18
const MAX_FAMILY_SIZE := 4

class Family extends RefCounted:
	signal balance_changed

	var balance := 0:
		set(amount):
			if amount != balance:
				balance = amount
				balance_changed.emit()

var family: Family
var money: int:
	get:
		return family.balance if family != null else 0
	set(amount):
		family.balance = amount

var _visit: Routes.Visit  # Cuadrado de destino y puntos del camino.
var _activity := Activity.WORK
var _arrival_activity := Activity.WORK
var _day := 0
var _birth_day := 0
var _trip_day := 0
var _ate_today := false
var _days_without_food := 0
var _afforded_rent_today: Variant = null
var _afforded_transport_today := true
var _worked_today := false
var _workplace: Polygon2D
var _last_job_review_day := 0
var _visited_neighbor_today := false
var _neighbor_visit_decision := NeighborVisitDecision.PENDING
var _movement := Movement.EXITING:
	set(next_movement):
		if _movement == next_movement:
			return
		if _movement == Movement.WAITING_FOR_TRAM:
			_release_tram_wait()
			if next_movement != Movement.RIDING_TRAM:
				show()
		_movement = next_movement
		if _movement == Movement.WAITING_FOR_TRAM:
			_visit.tram.add_waiting_passenger(_visit.boarding_stop, _visit.alighting_stop, get_instance_id())
			hide()
var _door_building: Polygon2D
var _service: ServiceQueue
var _tram: Routes.TramLine
var _last_boarded_line := 0
var _prepaid_line := 0
var _alighting_stop := 0
var _walk_segment_start := Vector2.INF
var _waypoint := 0:  # Índice del siguiente punto del camino.
	set(value):
		_waypoint = value
		_walk_segment_start = Vector2.INF
var _route_revision := -1  # Versión del mapa con la que se calculó la ruta.
var _wait_remaining := 0.0
var _service_retry_remaining := 0.0
var _sleep_day := 0
var _sleep_remaining := 0.0
var _pending_sleep := 0.0  # Sueño interrumpido en partidas antiguas.
var _bedtime := randf_range(EARLIEST_BEDTIME, LATEST_BEDTIME)
var _departure_revision := -1
var _departure_path := PackedVector2Array()
var _departure_waypoint := 1


func _ready() -> void:
	add_to_group(MAP_GROUP)
	if home_building != null:
		settle_at_home()


func settle_at_home() -> void:
	_door_building = home_building
	global_position = home_building.global_position
	hide()


func walk_inbound(target: Vector2, duration: float) -> void:
	_walk_to(target, duration)


func has_completed_full_day() -> bool:
	return _day > _birth_day


func needs_met(free_rent: bool) -> int:
	var rent_covered: bool = free_rent if _afforded_rent_today == null else _afforded_rent_today
	return int(_ate_today) + int(rent_covered) + int(_afforded_transport_today)


func record_rent_payment(affordable: bool) -> void:
	_afforded_rent_today = affordable


func can_work() -> bool:
	return age >= minimum_working_age


func update_working_age(value: int) -> void:
	var could_work := can_work()
	minimum_working_age = value
	if could_work == can_work() or is_leaving_city():
		return
	if can_work():
		if not _worked_today and _activity in [Activity.FREE_TIME, Activity.REST_HOME]:
			_activity = Activity.WORK
			if _visit == null and _service == null:
				_cancel_route_request()
				_route_revision = -1
	else:
		_set_workplace(null)
		if _activity == Activity.WORK:
			_activity = Activity.FREE_TIME
		_cancel_work_trip()


func _daytime_activity() -> Activity:
	return Activity.WORK if can_work() and not _worked_today else Activity.FREE_TIME


func _pay_rent_if_due() -> void:
	if _afforded_rent_today == null:
		rent_due.emit()


func begin_day(day: int) -> void:
	if is_leaving_city():
		return
	_last_boarded_line = 0
	_prepaid_line = 0
	_cancel_route_request()
	_release_service()
	if _movement == Movement.WAITING_FOR_TRAM:
		_movement = Movement.TRAVELING
	if _day == 0:
		_birth_day = day
	elif has_completed_full_day() and not _ate_today:
		_days_without_food += 1
		if is_leaving_city():
			_start_departure()
			return

	_day = day
	_ate_today = false
	_afforded_rent_today = null
	_afforded_transport_today = true
	_worked_today = false
	_visited_neighbor_today = false
	_neighbor_visit_decision = NeighborVisitDecision.PENDING
	if _pending_sleep > 0.0:
		return
	if not _is_returning_home():
		_activity = _daytime_activity()
	_wait_remaining = 0.0
	_visit = null
	_route_revision = -1


func on_building_demolished(building: Polygon2D) -> void:
	if building == home_building:
		_leave_city()
		return
	on_building_entrance_closed(building, building)


func on_building_entrance_closed(building: Polygon2D, exit_building: Polygon2D) -> void:
	if _workplace == building:
		_set_workplace(exit_building if exit_building != building else null)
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
	_release_service()
	_wait_remaining = 0.0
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


func is_leaving_city() -> bool:
	return _days_without_food >= MAX_DAYS_WITHOUT_FOOD


func start_family_departure() -> void:
	if not is_leaving_city():
		_days_without_food = MAX_DAYS_WITHOUT_FOOD
		_start_departure()


func _start_departure() -> void:
	_cancel_route_request()
	_set_workplace(null)
	_release_service()
	_wait_remaining = 0.0
	_sleep_remaining = 0.0
	_pending_sleep = 0.0
	if _movement == Movement.ENTERING:
		_movement = Movement.EXITING
	elif _movement != Movement.EXITING and _movement != Movement.RIDING_TRAM:
		_movement = Movement.TRAVELING
	_visit = null
	if _movement == Movement.TRAVELING:
		show()
	represented_by_group = false
	queue_redraw()


func _walk_to_city_exit(delta: float) -> void:
	if _movement == Movement.RIDING_TRAM:
		_ride_tram()
		return
	if _movement == Movement.EXITING:
		if _move_to_access(Routes.access_point(_door_building), delta):
			_movement = Movement.TRAVELING
		return
	if _departure_revision != routes.revision:
		routes.queue_route_request(get_instance_id(), _plan_departure)
		return
	if _departure_path.is_empty():
		return
	var remaining := delta
	while _departure_waypoint < _departure_path.size():
		var target := _departure_path[_departure_waypoint]
		var speed := routes.walking_speed(global_position)
		var duration := minf(remaining, global_position.distance_to(target) / speed)
		_walk_to(global_position.move_toward(target, speed * duration), duration)
		if not global_position.is_equal_approx(target):
			return
		global_position = target
		remaining -= duration
		_departure_waypoint += 1
	_leave_city()


func _plan_departure(request: Routes.RouteRequest) -> void:
	var path := await routes.find_requested_path(global_position, city_exit, request)
	if not routes.request_is_current(request):
		return
	_departure_path = path
	_departure_waypoint = 1
	_departure_revision = request.revision


func _leave_city() -> void:
	if is_queued_for_deletion():
		return
	_cancel_route_request()
	_set_workplace(null)
	_release_service()
	_release_tram_wait()
	_release_tram_seat()
	set_physics_process(false)
	hide()
	queue_free()
	departed.emit()


func _physics_process(delta: float) -> void:
	if _resumed_physics_frame >= 0:
		if _resumed_physics_frame == Engine.get_physics_frames():
			return
		_resumed_physics_frame = -1
	_advance_movement(delta)


func _advance_movement(delta: float) -> void:
	if is_leaving_city():
		_walk_to_city_exit(delta)
		return
	# Godot llama a esta función en cada actualización de física.
	# Si el habitante está de visita, espera antes de buscar otro destino.
	if _door_building == null:
		return
	if _sleep_remaining > 0.0:
		_sleep_remaining = maxf(0.0, _sleep_remaining - delta)
		return
	if _wait_remaining > 0.0:
		_wait_remaining -= delta
		if _wait_remaining <= 0.0 and _service != null:
			_complete_service()
		return

	if _movement in [Movement.EXITING, Movement.TRAVELING, Movement.PARKING]:
		_check_bedtime()
		if _sleep_remaining > 0.0:
			return
		if _activity == Activity.REST_HOME and _is_inside_home():
			return
		if _activity == Activity.FREE_TIME and _finished_daily_activities():
			_activity = Activity.RETURN_HOME
			_cancel_route_request()
			_route_revision = -1

	var leaving_home := _movement == Movement.EXITING and _door_building == home_building
	if _activity == Activity.WORK and (_visit == null or _arrival_activity == Activity.WORK) \
			and (leaving_home or _movement == Movement.TRAVELING) \
			and current_hour.is_valid() and float(current_hour.call()) < _work_departure_hour():
		return

	# Dentro del cuadrado, cruza únicamente el acceso asignado.
	match _movement:
		Movement.EXITING:
			if _move_to_access(Routes.access_point(_door_building), delta):
				_movement = Movement.TRAVELING
			return
		Movement.ENTERING:
			if _move_to_access(_door_building.global_position, delta):
				_complete_arrival()
				_movement = Movement.EXITING
			return
		Movement.PARKING:
			var offset := Routes.PARKING_OFFSET + Vector2(0, parking_offset_y)
			if _move_to_access(Routes.access_point(home_building, offset), delta):
				_movement = Movement.TRAVELING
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
			routes.queue_route_request(get_instance_id(), _resolve_route_request)
			return
	if _visit == null:
		if _activity == Activity.WORK or _is_returning_home() \
				or (_activity == Activity.FREE_TIME and not _ate_today and money >= _food_price()):
			_service_retry_remaining -= delta
			if _service_retry_remaining <= 0.0:
				_route_revision = -1
		return

	if defer_walking.is_valid() and _waypoint < _visit.points.size() \
			and _visit.tram == null and defer_walking.call(self, _visit.points[_waypoint], delta, _bedtime):
		_deferred_visit = _visit
		set_physics_process(false)
		return

	var remaining := delta
	while _waypoint < _visit.points.size():
		var target := _visit.points[_waypoint]
		if not _walk_segment_start.is_finite():
			_walk_segment_start = global_position
		var distance := global_position.distance_to(target)
		var speed := routes.walking_speed(global_position)
		var step := speed * remaining
		if distance > step:
			_walk_to(global_position.move_toward(target, step), remaining)
			return
		_walk_to(target, distance / speed)
		routes.remember_walked_segment(_walk_segment_start, target)
		remaining -= distance / speed
		_waypoint += 1

	if _visit.tram != null:
		_movement = Movement.WAITING_FOR_TRAM
		return

	# La ruta exterior termina en la entrada del cuadrado.
	_door_building = _visit.building
	_movement = Movement.ENTERING
	_visit = null
	_route_revision = -1
	if _service != null:
		_service.admit(get_instance_id())


func resume_walking(steps: int, step_delta: float, advance_current_tick: bool) -> void:
	if is_queued_for_deletion():
		return
	var visit := _deferred_visit
	_deferred_visit = null
	set_physics_process(true)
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
	var target := visit.points[_waypoint]
	var stride := Routes.WALK_SPEED * step_delta
	if not _walk_segment_start.is_finite():
		_walk_segment_start = start
	# Conserva las muestras del sendero aunque la posición se actualice una sola vez.
	for step in steps:
		walked.emit(start.move_toward(target, stride * (step + 0.5)), step_delta)
	global_position = start.move_toward(target, stride * steps)


func _wait_for_tram() -> void:
	if _route_revision != routes.revision:
		_movement = Movement.TRAVELING
		return
	var prepaid := _prepaid_line == _visit.tram.line_number
	var fare := 0 if prepaid else _visit.tram.fare
	if fare > maxi(0, money):
		_afforded_transport_today = false
		_walk_instead_of_tram()
	elif _visit.tram.try_board(_visit.boarding_stop, _visit.alighting_stop, get_instance_id(), money, prepaid):
		_tram = _visit.tram
		_last_boarded_line = _tram.line_number
		_prepaid_line = 0
		_alighting_stop = _visit.alighting_stop
		money -= fare
		_movement = Movement.RIDING_TRAM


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
	global_position = _tram.stop_position(_alighting_stop)
	_release_tram_seat()
	show()
	_movement = Movement.TRAVELING
	if _visit != null:
		_visit.tram = null
		_visit.points = _visit.after_tram
		_waypoint = 0


func _move_to_access(target: Vector2, delta: float) -> bool:
	var distance := routes.walking_speed(global_position) * delta
	var reached := global_position.distance_to(target) <= distance
	global_position = global_position.move_toward(target, distance)
	# El habitante solo se dibuja cuando ha salido por completo del cuadrado.
	var right_edge := _door_building.polygon[2].x
	var entrance := _door_building.get_node("Entrance") as Polygon2D
	visible = entrance.to_local(global_position).x >= right_edge + RADIUS
	return reached


func _is_returning_home() -> bool:
	return _activity in [Activity.RENT_HOME, Activity.RETURN_HOME, Activity.SLEEP_HOME] \
		or (_activity == Activity.REST_HOME and not _is_inside_home())


func _is_inside_home() -> bool:
	return _door_building == home_building and global_position.is_equal_approx(home_building.global_position)


func _finished_daily_activities() -> bool:
	var finished_visiting := _visited_neighbor_today or _neighbor_visit_decision == NeighborVisitDecision.SKIP
	return _ate_today and (not can_work() or (_worked_today and finished_visiting))


func _wants_to_visit_neighbor() -> bool:
	if not can_work() or not _ate_today or _visited_neighbor_today:
		return false
	if _neighbor_visit_decision == NeighborVisitDecision.PENDING:
		_neighbor_visit_decision = NeighborVisitDecision.VISIT \
				if randi_range(1, 100) <= NEIGHBOR_VISIT_PERCENT else NeighborVisitDecision.SKIP
	return _neighbor_visit_decision == NeighborVisitDecision.VISIT


func _check_bedtime() -> void:
	if _activity != Activity.SLEEP_HOME and _activity != Activity.RENT_HOME \
			and _pending_sleep == 0.0 and _sleep_day < _day \
			and current_hour.is_valid() and float(current_hour.call()) >= _bedtime:
		_sleep_day = _day
		_cancel_route_request()
		_release_service()
		_visit = null
		_route_revision = -1
		_activity = Activity.SLEEP_HOME
	if _activity == Activity.SLEEP_HOME and _is_inside_home():
		_start_sleep()


func _start_sleep() -> void:
	if not can_work():
		_pay_rent_if_due()
	if _pending_sleep > 0.0:
		_sleep_remaining = _pending_sleep
		_pending_sleep = 0.0
	else:
		_sleep_remaining = HOME_DURATION
	_activity = _daytime_activity()
	hide()


func _plan_route(request: Routes.RouteRequest) -> void:
	var budget := -1 if _pending_sleep > 0.0 else maxi(0, money)
	if _visit != null:
		# Si cambia el mapa, intenta conservar el destino del trayecto actual.
		var updated_visit := await routes.find_requested_visit(global_position, _visit.building, transport_preferences, budget, request)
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
			await _plan_service_trip(Routes.ServicePurpose.WORK, request)
			if _visit == null and routes.request_is_current(request):
				await _plan_food_trip(request)
		Activity.RENT_HOME, Activity.RETURN_HOME, Activity.SLEEP_HOME, Activity.REST_HOME:
			var visit := await routes.find_requested_visit(global_position, home_building, transport_preferences, budget, request)
			if routes.request_is_current(request):
				_visit = visit
		Activity.FREE_TIME:
			await _plan_food_trip(request)
			if _visit == null and routes.request_is_current(request) and _wants_to_visit_neighbor():
				_arrival_activity = Activity.VISIT_NEIGHBOR
				var visit := await routes.find_random_visit(global_position, color, home_building, transport_preferences, maxi(0, money), request)
				if routes.request_is_current(request):
					_visit = visit


func _resolve_route_request(request: Routes.RouteRequest) -> void:
	if _movement != Movement.TRAVELING or _route_revision == routes.revision:
		return
	await _plan_route(request)
	if not routes.request_is_current(request) or _movement != Movement.TRAVELING:
		return
	_check_transport_affordability()
	_waypoint = 0
	_route_revision = routes.revision
	_service_retry_remaining = SERVICE_RETRY_DELAY
	if _visit == null and global_position.is_equal_approx(Routes.access_point(home_building)):
		# Si aún no hay visitas, deja libre la salida.
		_movement = Movement.PARKING


func _food_price() -> int:
	return indexed_price.call(FOOD_PRICE) if indexed_price.is_valid() else FOOD_PRICE


func _plan_food_trip(request: Routes.RouteRequest) -> void:
	if _ate_today or money < _food_price():
		return
	await _plan_service_trip(Routes.ServicePurpose.SHOPPING, request)
	if routes.request_is_current(request) and _visit != null:
		_arrival_activity = Activity.BUY_FOOD


func _work_departure_hour() -> float:
	if is_instance_valid(_workplace):
		return float(_workplace.opening_minute) / 60.0
	return JOB_SEARCH_START_HOUR


func _plan_service_trip(purpose: Routes.ServicePurpose, request: Routes.RouteRequest) -> void:
	var visit: Routes.Visit
	var review_job := false
	if purpose == Routes.ServicePurpose.WORK and _workplace != null:
		review_job = _day - _last_job_review_day >= JOB_REVIEW_INTERVAL_DAYS
		visit = await routes.reserve_workplace_visit(global_position, _workplace, home_building, transport_preferences, maxi(0, money), request, review_job)
	else:
		var fare_budget := money - _food_price() if purpose == Routes.ServicePurpose.SHOPPING else money
		visit = await routes.reserve_service_visit(global_position, purpose, home_building, transport_preferences, maxi(0, fare_budget), request)
	if not routes.request_is_current(request):
		return
	if review_job:
		_last_job_review_day = _day
	_visit = visit
	if _visit != null:
		_service = _visit.service
		if purpose == Routes.ServicePurpose.WORK and _workplace != _visit.building:
			_set_workplace(_visit.building)
			_last_job_review_day = _day


func _set_workplace(building: Polygon2D) -> void:
	if _workplace == building or (building != null and not can_work()):
		return
	if building != null:
		building.employment_service().assign_job(get_instance_id())
	if is_instance_valid(_workplace):
		_workplace.employment_service().release_job(get_instance_id())
	_workplace = building


func restore_workplace(building: Polygon2D) -> void:
	_set_workplace(building)


func _check_transport_affordability() -> void:
	if not _afforded_transport_today or _visit == null or _pending_sleep > 0.0:
		return
	var budget := maxi(0, money)
	if budget >= Routes.TramLine.MAX_FARE:
		return
	var unrestricted := routes.find_visit(
		global_position, _visit.building, transport_preferences, Routes.TramLine.MAX_FARE
	)
	if unrestricted != null and unrestricted.tram != null and unrestricted.tram.fare > budget \
			and unrestricted.tram.line_number != _prepaid_line:
		_afforded_transport_today = false


func _complete_arrival() -> void:
	_last_boarded_line = 0
	_prepaid_line = 0
	if _arrival_activity == Activity.SLEEP_HOME:
		_start_sleep()
		return
	if _arrival_activity == Activity.RETURN_HOME:
		if not can_work():
			_pay_rent_if_due()
		_activity = _daytime_activity()
		if _finished_daily_activities():
			_activity = Activity.REST_HOME
		return
	if _arrival_activity == Activity.REST_HOME:
		_activity = Activity.REST_HOME if _trip_day == _day else _daytime_activity()
		return
	if _trip_day != _day:
		return

	match _arrival_activity:
		Activity.WORK:
			_wait_remaining = WORK_DURATION
		Activity.RENT_HOME:
			_pay_rent_if_due()
			_activity = Activity.FREE_TIME
		Activity.BUY_FOOD:
			_wait_remaining = PURCHASE_DURATION
		Activity.VISIT_NEIGHBOR:
			_visited_neighbor_today = true
			_wait_remaining = VISIT_DURATION
			_activity = Activity.RETURN_HOME


func _complete_service() -> void:
	match _arrival_activity:
		Activity.WORK:
			shift_completed.emit(_door_building)
			_worked_today = true
			_activity = Activity.RENT_HOME
		Activity.BUY_FOOD:
			var price := _food_price()
			if _door_building.try_sell_food(money, price):
				money -= price
				_ate_today = true
				_days_without_food = 0
				_activity = Activity.RETURN_HOME
			elif money < _food_price():
				_activity = Activity.RETURN_HOME
	_release_service()


func _release_service() -> void:
	if _service != null:
		_service.release(get_instance_id())
		_service = null


func _release_tram_wait() -> void:
	if _movement == Movement.WAITING_FOR_TRAM and _visit != null and is_instance_valid(_visit.tram):
		_visit.tram.remove_waiting_passenger(_visit.boarding_stop, _visit.alighting_stop, get_instance_id())


func _release_tram_seat() -> void:
	if is_instance_valid(_tram):
		_tram.alight(get_instance_id())
	_tram = null


func _exit_tree() -> void:
	_cancel_route_request()
	_set_workplace(null)
	_release_service()
	_release_tram_wait()
	_release_tram_seat()


func _cancel_route_request() -> void:
	if routes != null:
		routes.cancel_route_request(get_instance_id())


func _walk_to(target: Vector2, duration: float) -> void:
	if duration > 0.0:
		walked.emit(global_position.lerp(target, 0.5), duration)
	global_position = target


func _draw() -> void:
	if represented_by_group:
		return
	var coat := DEPARTURE_COLOR if is_leaving_city() else color
	var outline := Color("#293746")
	draw_line(Vector2(-1.7, 3), Vector2(1.7, 3), Color(0.1, 0.16, 0.22, 0.25), 1.5, true)
	draw_line(Vector2(-0.9, 0.8), Vector2(-0.9, 2.8), outline, 1.25, true)
	draw_line(Vector2(0.9, 0.8), Vector2(0.9, 2.8), outline, 1.25, true)
	draw_circle(Vector2(0, 0.2), 2.6, outline, true, -1.0, true)
	draw_circle(Vector2(0, 0.25), 2.0, coat, true, -1.0, true)
	draw_circle(Vector2(0, -2.65), 1.85, outline, true, -1.0, true)
	draw_circle(Vector2(0, -2.8), 1.25, Color("#f0d9bf"), true, -1.0, true)

func save_progress(indices: Dictionary) -> Dictionary:
	return {
		"slot": roundi(parking_offset_y / 6.0) + 1,
		"age": age,
		"full_name": full_name,
		"walking": transport_preferences.walking, "tram": transport_preferences.tram,
		"activity": _activity, "birth": _birth_day, "ate": _ate_today,
		"motion": _save_motion(indices), "days_without_food": _days_without_food,
		"workplace": indices.get(_workplace, -1),
		"last_job_review_day": _last_job_review_day,
		"afforded_rent": _afforded_rent_today, "afforded_transport": _afforded_transport_today,
		"worked": _worked_today, "visited": _visited_neighbor_today,
		"neighbor_visit_decision": _neighbor_visit_decision,
		"sleep_day": _sleep_day, "sleep_remaining": _sleep_remaining, "bedtime": _bedtime,
		"sleep_after_stroll": _pending_sleep,
		"prepaid_line": _prepaid_line,
	}


func _save_motion(indices: Dictionary) -> Dictionary:
	var save_games := get_node("/root/SaveGames")
	var motion := {
		"position": save_games.vector_data(global_position), "visible": visible,
		"movement": _movement, "door": indices[_door_building],
		"arrival_activity": _arrival_activity, "trip_day": _trip_day,
		"wait": maxf(0.0, _wait_remaining), "retry": maxf(0.0, _service_retry_remaining),
		"service": _service != null, "route_current": _route_revision == routes.revision,
	}
	if _visit != null:
		var trip := {
			"destination": indices[_visit.building],
			"points": save_games.points_data(_visit.points.slice(_waypoint)),
		}
		if _visit.tram != null:
			trip["line"] = _visit.tram.line_number
			trip["boarding"] = _visit.boarding_stop
			trip["alighting"] = _visit.alighting_stop
			trip["after_tram"] = save_games.points_data(_visit.after_tram)
		motion["visit"] = trip
	if _movement == Movement.RIDING_TRAM:
		motion["ride"] = {
			"line": _tram.line_number, "alighting": _alighting_stop,
			"train": _tram.passenger_train_index(get_instance_id()),
		}
	return motion


func restore_motion(motion: Dictionary, buildings: Array, trams: Dictionary) -> void:
	var save_games := get_node("/root/SaveGames")
	global_position = save_games.read_vector(motion.position)
	_door_building = buildings[int(motion.door)]
	_arrival_activity = int(motion.arrival_activity) as Activity
	_trip_day = int(motion.trip_day)
	_wait_remaining = float(motion.wait)
	_service_retry_remaining = float(motion.retry)
	if motion.has("visit"):
		var trip: Dictionary = motion.visit
		_visit = Routes.Visit.new()
		_visit.building = buildings[int(trip.destination)]
		_visit.points = save_games.read_points(trip.points)
		if trip.has("line"):
			_visit.tram = trams[int(trip.line)]
			_visit.boarding_stop = int(trip.boarding)
			_visit.alighting_stop = int(trip.alighting)
			_visit.after_tram = save_games.read_points(trip.after_tram)
	if motion.service and (_arrival_activity != Activity.WORK or can_work()):
		var destination := _visit.building if _visit != null else _door_building
		_service = destination.employment_service() if _arrival_activity == Activity.WORK else destination.get("service")
		_service.restore_place(get_instance_id(), _visit == null)
		if _visit != null:
			_visit.service = _service
	if motion.route_current:
		_route_revision = routes.revision
	_movement = int(motion.movement) as Movement
	visible = motion.visible
	if _activity == Activity.LEGACY_STROLL or _pending_sleep > 0.0:
		_activity = Activity.SLEEP_HOME if _pending_sleep > 0.0 else Activity.REST_HOME
		# Descarta el destino intermedio y recalcula el regreso a casa.
		if _visit != null and _movement == Movement.TRAVELING:
			_visit = null
			_route_revision = -1
	_restore_entrance_alignment()
	if _movement == Movement.RIDING_TRAM:
		_tram = trams[int(motion.ride.line)]
		_alighting_stop = int(motion.ride.alighting)
		_last_boarded_line = _tram.line_number
		_prepaid_line = 0
		_tram.restore_passenger(get_instance_id(), int(motion.ride.get("train", 0)))
	if not can_work():
		_cancel_work_trip()


func _cancel_work_trip() -> void:
	if _arrival_activity == Activity.WORK:
		_cancel_route_request()
		_release_service()
		if _movement == Movement.ENTERING:
			_movement = Movement.EXITING
		elif _movement == Movement.WAITING_FOR_TRAM:
			_movement = Movement.TRAVELING
		_visit = null
		_wait_remaining = 0.0
		_route_revision = -1
		_arrival_activity = _activity


func _restore_entrance_alignment() -> void:
	# Las partidas afectadas podían guardar trayectos hacia el antiguo acceso derecho.
	if _visit != null:
		var destination := _visit.building
		var old_access := destination.to_global(Routes.ACCESS_OFFSET)
		var points := _visit.after_tram if _visit.tram != null else _visit.points
		if (not points.is_empty() and points[-1].is_equal_approx(old_access)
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
		_move_to_access(global_position, 0.0)


func restore_progress(state: Dictionary, day: int) -> void:
	transport_preferences = Routes.TransportPreferences.new(int(state.walking), int(state.tram))
	_day = day
	_birth_day = int(state.birth)
	age = int(state.get("age", age))
	full_name = state.get("full_name", full_name)
	_activity = int(state.activity) as Activity
	_ate_today = state.ate
	_days_without_food = int(state.get("days_without_food", 0))
	_afforded_rent_today = state.get("afforded_rent", true)
	_afforded_transport_today = state.get("afforded_transport", true)
	_worked_today = state.worked
	_last_job_review_day = int(state.get("last_job_review_day", day))
	_visited_neighbor_today = state.visited
	_neighbor_visit_decision = int(state.get("neighbor_visit_decision", NeighborVisitDecision.PENDING)) as NeighborVisitDecision
	_sleep_day = int(state.get("sleep_day", 0))
	_sleep_remaining = float(state.get("sleep_remaining", 0.0))
	_pending_sleep = float(state.get("sleep_after_stroll", 0.0))
	_bedtime = float(state.get("bedtime", _bedtime))
	_prepaid_line = int(state.prepaid_line)
	if not state.has("motion"):
		if _activity == Activity.LEGACY_STROLL:
			_activity = Activity.SLEEP_HOME if _pending_sleep > 0.0 else Activity.REST_HOME
		elif _activity == Activity.WORK and _worked_today:
			_activity = Activity.RENT_HOME
	if not can_work() and _activity == Activity.WORK:
		_activity = Activity.FREE_TIME
