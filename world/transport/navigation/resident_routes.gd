extends RefCounted

const RegionalWalkingSearch := preload("res://world/transport/navigation/regional_walking_search.gd")
const PedestrianSpacing := preload("res://world/transport/navigation/pedestrian_spacing.gd")
const ServiceQueue := preload("res://buildings/service_queue.gd")
const TramLine := preload("res://world/transport/tram_line.gd")
const PedestrianStreet := preload("res://world/transport/pedestrian_street.gd")
const EDGE_TOLERANCE := 0.001
const OBSTACLE_CELL_SIZE := 96.0
const STREET_CELL_SIZE := 96.0
const SERVICE_CELL_SIZE := 192.0
const ACCESS_OFFSET := Vector2(28.0, 0.0)
const PARKING_OFFSET := Vector2(32.0, 0.0)
const ACCESS_AREA := Rect2(24, -10, 12, 20)
const WORK_COLOR := Color(0, 0.65, 0.2)
const FOOD_COLOR := Color(0.1, 0.35, 1)
const NEARBY_DESTINATION_COUNT := 3

const WALK_SPEED := 85.0
const STREET_SPEED := WALK_SPEED * PedestrianStreet.SPEED_MULTIPLIER

const MAX_PREFERENCE := 50
const START_ID := 0
const ARRIVAL_ID := 1
const ROUTE_BUDGET_USEC := 3000
const MAX_REQUESTS_PER_FRAME := 8
const MAX_PATH_WORKERS := 8
const MAX_SHARED_VISITS := 4096
const WALKING_CACHE_BUDGET := 8 * 1024 * 1024
const WALKING_CACHE_EXTRA_RAM_THRESHOLD := 1024 * 1024 * 1024
const MAX_GEOMETRY_CHANGES := 256
# Estimación del índice, la entrada y sus vistas en ambos sentidos.
const WALKING_CACHE_ENTRY_BYTES := 320
const ROUTE_POINT_BYTES := 16
const FREQUENT_VISIT_USES := 2
const SHARED_VISIT_REFRESH_ID := -1
const SHARED_VISIT_NIGHT_MINUTES := 360
const TRAIL_CELL_SIZE := 128.0
const MIN_TRAIL_LENGTH := 48.0
const TRAILS_PER_CELL := 4
const MAX_TRAIL_DETOUR := 1.10
const ROUTE_EXPERIMENT := "--rutas-provisionales"
const GROUPED_VISITS_EXPERIMENT := "--agrupar-viajes"
const EXPERIMENT_DESTINATIONS := 64
const EXPERIMENT_APPROACHES := 8
const EXPERIMENT_APPROACH_DETOUR := 1.20

class TransportPreferences:
	var walking: int
	var tram: int

	func _init(walking_preference: int, tram_preference: int) -> void:
		walking = clampi(walking_preference, 1, MAX_PREFERENCE)
		tram = clampi(tram_preference, 1, MAX_PREFERENCE)

class RoutePoints:
	# El array se entrega a la ruta y sus lectores solo acceden por índice.
	var _points: PackedVector2Array
	var _reverse: bool
	var _skip: int
	var duration: float

	func _init(points := PackedVector2Array(), reverse := false, skip := 0, travel_time := -1.0) -> void:
		_points = points
		_reverse = reverse
		_skip = mini(skip, points.size())
		duration = travel_time

	func size() -> int:
		return _points.size() - _skip

	func is_empty() -> bool:
		return size() == 0

	func point_at(index: int) -> Vector2:
		var offset := index + _skip
		return _points[_points.size() - 1 - offset] if _reverse else _points[offset]

	func last() -> Vector2:
		return point_at(size() - 1)

	func to_packed() -> PackedVector2Array:
		var result := PackedVector2Array()
		result.resize(size())
		for index in result.size():
			result[index] = point_at(index)
		return result

	func with_first(point: Vector2) -> RoutePoints:
		var result := PackedVector2Array()
		result.resize(size() + 1)
		result[0] = point
		for index in size():
			result[index + 1] = point_at(index)
		return RoutePoints.new(result)

class Visit:
	var building: Polygon2D
	var origin: Vector2
	var points := RoutePoints.new()
	var service: ServiceQueue
	var tram: TramLine
	var boarding_stop := 0
	var alighting_stop := 0
	var after_tram := RoutePoints.new()
	var travel_time := INF
	var return_visit: Visit
	var commute_leg := false
	var preferred_fare := -1
	var shared_key: Array = []

	func copy_route() -> Visit:
		var visit := Visit.new()
		visit.building = building
		visit.origin = origin
		visit.points = points
		visit.tram = tram
		visit.boarding_stop = boarding_stop
		visit.alighting_stop = alighting_stop
		visit.after_tram = after_tram
		visit.travel_time = travel_time
		visit.preferred_fare = preferred_fare
		visit.shared_key = shared_key
		return visit

	func for_commute(service_queue: ServiceQueue = null) -> Visit:
		var visit := copy_route()
		visit.service = service_queue
		visit.commute_leg = true
		return visit

	func save_route(saves: Node, route_ids: Dictionary) -> Dictionary:
		var state := {
			"points": saves.route_points_ref(points, route_ids),
			"duration": travel_time, "preferred_fare": preferred_fare,
		}
		if tram != null:
			state["line"] = tram.line_number
			state["boarding"] = boarding_stop
			state["alighting"] = alighting_stop
			state["after_tram"] = saves.route_points_ref(after_tram, route_ids)
		return state

	static func restore_route(saves: Node, state: Dictionary, start: Vector2, destination: Polygon2D, trams: Dictionary, restored_paths: Dictionary) -> Visit:
		var visit := Visit.new()
		visit.origin = start
		visit.building = destination
		visit.points = saves.read_route_points(state.points, restored_paths)
		visit.travel_time = float(state.duration)
		visit.preferred_fare = int(state.get("preferred_fare", -1))
		if state.has("line"):
			visit.tram = trams[int(state.line)]
			visit.boarding_stop = int(state.boarding)
			visit.alighting_stop = int(state.alighting)
			visit.after_tram = saves.read_route_points(state.after_tram, restored_paths)
		return visit

class SharedVisit:
	var visit: Visit
	var revision: int
	var network_revision: int
	var uses := 0
	var used_for_shopping_or_visits := false
	var fare_budget: int
	var preferences: TransportPreferences

class PendingVisit:
	var owner: RouteRequest
	var waiting: Array[RouteRequest] = []
	var visit: Visit
	var complete := false

class TramAccess:
	var evaluated := false
	var line: TramLine
	var stop := -1
	var path: RoutePoints
	var duration := INF

class WalkingPath:
	var points: PackedVector2Array:
		set(value):
			points = value
			_forward = null
			_backward = null
	var geometry_revision := -1
	var duration := -1.0
	var trail_day := -1
	var uses_shared_trail := false
	var _forward: RoutePoints
	var _backward: RoutePoints

	func byte_cost() -> int:
		return WALKING_CACHE_ENTRY_BYTES + points.size() * ROUTE_POINT_BYTES

	func view(reverse: bool, skip: int) -> RoutePoints:
		if skip == 0:
			return RoutePoints.new(points, reverse, 0, duration)
		if reverse:
			if _backward == null:
				_backward = RoutePoints.new(points, true, 1, duration)
			return _backward
		if _forward == null:
			_forward = RoutePoints.new(points, false, 1, duration)
		return _forward

class QueuedRoute:
	var callback: Callable
	var sequence: int

class RouteRequest:
	signal resumed
	var resident_id: int
	var revision: int
	var fare_revision: int
	var cancelled := false
	var path_result := PackedVector2Array()

class PathJob:
	var start: Vector2
	var end: Vector2
	var geometry_revision: int
	var requests: Array[RouteRequest] = []
	var dispatch_index := 0
	var result_index := 0
	var points := PackedVector2Array()

class GeometryChange:
	var area: Rect2
	var added: bool

	func _init(obstacle: Rect2, adding: bool) -> void:
		area = obstacle
		added = adding

class NavigationSnapshot:
	var revision: int
	var bounds: Rect2
	var obstacles: Array[Rect2]
	var obstacles_by_cell: Dictionary[Vector2i, Array]
	var changes: Dictionary[int, GeometryChange]

	func _init(version: int, area: Rect2, geometry: Array[Rect2], cells: Dictionary[Vector2i, Array],
			history: Dictionary[int, GeometryChange]) -> void:
		revision = version
		bounds = area
		obstacles = geometry.duplicate()
		obstacles_by_cell = cells.duplicate(true)
		changes = history.duplicate()
		changes.make_read_only()
		obstacles.make_read_only()
		for bucket: Array in obstacles_by_cell.values():
			bucket.make_read_only()
		obstacles_by_cell.make_read_only()

class PathWorker:
	var solver: RefCounted
	var geometry_revision := -1
	var task_id := -1
	var job: PathJob
	var points := PackedVector2Array()

	func solve(start: Vector2, end: Vector2) -> void:
		points = solver._find_obstacle_path(start, end)

class ServiceCell:
	var coordinate: Vector2i
	var lower_bound: float

class ServiceCandidate:
	var building: Polygon2D
	var service: ServiceQueue
	var lower_bound: float
	var order: int

var bounds: Rect2:
	set(area):
		if area != bounds:
			bounds = area
			_geometry_changes = {}
			_advance_geometry_revision()
			_walking_paths.clear()
			_walking_cache_bytes = 0
var revision := 0
var commute_network_revision := 0
var _removed_obstacles: Dictionary[Rect2, int] = {}
var _forgotten_removal_revision := -1
var _clearance: float
var _buildings: Array[Polygon2D] = []
var _buildings_by_color: Dictionary[Color, Array] = {}
var _work_cells: Dictionary = {}
var _employment_services: Dictionary[Polygon2D, ServiceQueue] = {}
var _building_order: Dictionary[Polygon2D, int] = {}
var _next_building_order := 0
var _closed_buildings: Dictionary[Polygon2D, bool] = {}
var _obstacles: Array[Rect2] = []
var _obstacles_by_cell: Dictionary[Vector2i, Array] = {}
var _segment_obstacles_checked: Dictionary[Rect2, bool] = {}
var _tram_lines: Array[TramLine] = []
var _fixed_points: Dictionary[Vector2, int] = {}
var _walking_paths: Dictionary[Vector4, WalkingPath] = {}
var _walking_cache_bytes := 0
var _walking_cache_budget := 0
var _used_trails: Dictionary[Vector2i, Array] = {}
var _trail_day := 0
var _route_requests: Dictionary[int, QueuedRoute] = {}
var _route_sequence := 0
var _suspended_requests: Dictionary[int, RouteRequest] = {}
var _route_deadline := 0
var _fare_revision := 0
var _graph := AStar2D.new()
var _navigation_corners: Dictionary[Vector2, bool] = {}
var _graph_points: Dictionary[Vector2, int] = {}
var _next_graph_point := 2
# Cada par, visible o bloqueado, ocupa una sola celda según su longitud.
var _graph_segments: Array[Dictionary] = []
var _streets: Array[PedestrianStreet] = []
var _street_segments: Array[PackedVector2Array] = []
var _street_segments_by_cell: Dictionary[Vector2i, Array] = {}
var _graph_revision := -1
var _walking_region_size: float
var _regional_search: RegionalWalkingSearch
var _geometry_revision := 0
var _geometry_changes: Dictionary[int, GeometryChange] = {}
var _navigation_snapshot: NavigationSnapshot
var _path_workers: Array[PathWorker] = []
var _path_jobs: Dictionary[Vector4, PathJob] = {}
var _waiting_path_jobs: Dictionary[PathJob, bool] = {}
var _completed_path_jobs: Dictionary[PathJob, bool] = {}
var _shared_visits: Dictionary[Array, SharedVisit] = {}
var provisional_routes := OS.get_cmdline_user_args().has(ROUTE_EXPERIMENT)
var _group_pending_visits := provisional_routes or OS.get_cmdline_user_args().has(GROUPED_VISITS_EXPERIMENT)
var route_measurement := OS.get_cmdline_user_args().has("--medir-rutas")
var route_measurements := {"requests": 0, "visits": 0, "path_jobs": 0, "joined_visits": 0, "reused_approaches": 0}
var _pending_visits: Dictionary[Array, PendingVisit] = {}
var _destination_approaches: Dictionary[Vector2, Array] = {}
var _failed_service_targets: Dictionary[Array, int] = {}
var _door_exit_frames: Dictionary[Polygon2D, int] = {}
var _shared_refresh_keys: Array = []
var _shared_refresh_day := -1
var _shared_refresh_revision := -1
var _shared_refresh_network := -1
var _shared_refresh_minute := -1

var _pedestrians: PedestrianSpacing
var pedestrian_detail_area: Rect2:
	get:
		return _pedestrians.pedestrian_detail_area
	set(area):
		_pedestrians.pedestrian_detail_area = area


func _init(radius: float, padding := 0.1, walking_region_size := 0.0) -> void:
	_clearance = radius + padding
	_pedestrians = PedestrianSpacing.new(radius)
	_walking_region_size = walking_region_size
	if walking_region_size > 0.0:
		_regional_search = RegionalWalkingSearch.new(walking_region_size)


func update_pedestrian(id: int, point: Vector2) -> void:
	_pedestrians.update_pedestrian(id, point)


func pedestrian_detail_applies(start: Vector2, end: Vector2) -> bool:
	return _pedestrians.pedestrian_detail_applies(start, end)


func pedestrian_step_is_clear(id: int, start: Vector2, end: Vector2, spacing_factor := 1.0) -> bool:
	return _pedestrians.pedestrian_step_is_clear(id, start, end, spacing_factor)


func pedestrian_detour_is_clear(start: Vector2, alternate: Vector2, target: Vector2) -> bool:
	return is_walkable(alternate) and _segment_is_clear(start, alternate) and _segment_is_clear(alternate, target)


func mark_door_exit(building: Polygon2D) -> void:
	_door_exit_frames[building] = Engine.get_physics_frames()


func door_exit_has_priority(building: Polygon2D) -> bool:
	# Conserva la prioridad independientemente del orden de los peatones en el paso de física.
	return Engine.get_physics_frames() - _door_exit_frames.get(building, -2) <= 1


func pedestrian_alighting_point(id: int, stop: Vector2) -> Vector2:
	if pedestrian_step_is_clear(id, stop, stop):
		return stop
	for direction: Vector2 in [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]:
		var candidate := stop + direction * _pedestrians.spacing
		if is_walkable(candidate) and _segment_is_clear(candidate, stop) \
				and pedestrian_step_is_clear(id, candidate, candidate):
			return candidate
	# La separación se retoma al caminar si todos los puntos de salida están ocupados.
	return stop


func queue_route_request(resident_id: int, callback: Callable) -> void:
	if not _route_requests.has(resident_id) and not _suspended_requests.has(resident_id):
		if route_measurement:
			route_measurements.requests += 1
		_enqueue_route_callback(resident_id, _start_route_request.bind(resident_id, callback))


func _enqueue_route_callback(resident_id: int, callback: Callable) -> void:
	var queued := QueuedRoute.new()
	queued.callback = callback
	queued.sequence = _route_sequence
	_route_sequence += 1
	_route_requests[resident_id] = queued


func resident_route_counts() -> Vector3i:
	var queued := 0
	for resident_id in _route_requests:
		if resident_id != SHARED_VISIT_REFRESH_ID and not _suspended_requests.has(resident_id):
			queued += 1

	var in_progress := 0
	for request in _suspended_requests.values():
		if _is_current_resident_request(request):
			in_progress += 1

	var waiting_for_worker := 0
	for job in _waiting_path_jobs:
		waiting_for_worker += _resident_requests_in_job(job)

	var calculating := 0
	for worker in _path_workers:
		if worker.task_id >= 0 and not WorkerThreadPool.is_task_completed(worker.task_id):
			calculating += _resident_requests_in_job(worker.job)

	var planning := in_progress - waiting_for_worker - calculating
	return Vector3i(calculating, planning, queued + waiting_for_worker)


func _resident_requests_in_job(job: PathJob) -> int:
	var count := 0
	for request in job.requests:
		if _suspended_requests.get(request.resident_id) == request and _is_current_resident_request(request):
			count += 1
	return count


func _is_current_resident_request(request: RouteRequest) -> bool:
	return request.resident_id != SHARED_VISIT_REFRESH_ID and request_is_current(request)


func _start_route_request(resident_id: int, callback: Callable) -> void:
	if callback.is_valid():
		var request := RouteRequest.new()
		request.resident_id = resident_id
		request.revision = revision
		request.fare_revision = _fare_revision
		callback.call(request)


func cancel_route_request(resident_id: int) -> void:
	_route_requests.erase(resident_id)
	var request: RouteRequest = _suspended_requests.get(resident_id)
	if request != null:
		_suspended_requests.erase(resident_id)
		request.cancelled = true
		request.resumed.emit()


func request_is_current(request: RouteRequest) -> bool:
	if request == null:
		return true
	return not request.cancelled and request.revision == revision and request.fare_revision == _fare_revision


func _route_checkpoint(request: RouteRequest) -> bool:
	if request == null:
		return true
	if not request_is_current(request):
		return false
	if Time.get_ticks_usec() >= _route_deadline:
		await _yield_route_request(request)
	return request_is_current(request)


func _yield_route_request(request: RouteRequest) -> void:
	_suspended_requests[request.resident_id] = request
	_enqueue_route_callback(request.resident_id, _resume_route_request.bind(request))
	await request.resumed


func _resume_route_request(request: RouteRequest) -> void:
	_suspended_requests.erase(request.resident_id)
	request.resumed.emit()


func process_route_requests() -> void:
	_route_deadline = Time.get_ticks_usec() + ROUTE_BUDGET_USEC
	_collect_path_tasks()
	_dispatch_path_jobs()
	_deliver_path_results()
	var sequence_limit := _route_sequence
	for processed in MAX_REQUESTS_PER_FRAME:
		if _route_requests.is_empty() or (processed > 0 and Time.get_ticks_usec() >= _route_deadline):
			return
		# Dictionary conserva el orden de inserción. Solo se consulta la primera entrada.
		var resident_id := 0
		for queued_id: int in _route_requests:
			resident_id = queued_id
			break
		var queued := _route_requests[resident_id]
		if queued.sequence >= sequence_limit:
			return
		_route_requests.erase(resident_id)
		if queued.callback.is_valid():
			queued.callback.call()


func has_pending_route_requests() -> bool:
	return not _route_requests.is_empty() or not _suspended_requests.is_empty()


func refresh_frequent_visits(day: int, hour: float) -> void:
	var minute := floori(hour * 60.0)
	if minute >= SHARED_VISIT_NIGHT_MINUTES or _suspended_requests.has(SHARED_VISIT_REFRESH_ID) \
			or _route_requests.has(SHARED_VISIT_REFRESH_ID):
		return
	if day != _shared_refresh_day or revision != _shared_refresh_revision \
			or commute_network_revision != _shared_refresh_network:
		_shared_refresh_day = day
		_shared_refresh_revision = revision
		_shared_refresh_network = commute_network_revision
		_shared_refresh_minute = -1
		_shared_refresh_keys.clear()
		for key in _shared_visits:
			var entry := _shared_visits[key]
			if entry.uses >= FREQUENT_VISIT_USES and (entry.revision != revision or entry.network_revision != commute_network_revision):
				_shared_refresh_keys.append(key)
	if minute == _shared_refresh_minute or _shared_refresh_keys.is_empty():
		return
	for index in mini(_shared_refresh_keys.size(), MAX_REQUESTS_PER_FRAME):
		var key: Array = _shared_refresh_keys.pop_back()
		var entry: SharedVisit = _shared_visits.get(key)
		if entry != null and not _shared_visit_is_current(key, entry):
			_shared_refresh_minute = minute
			queue_route_request(SHARED_VISIT_REFRESH_ID, _refresh_shared_visit.bind(key))
			return


func _refresh_shared_visit(request: RouteRequest, key: Array) -> void:
	var entry: SharedVisit = _shared_visits.get(key)
	var building := instance_from_id(key[1]) as Polygon2D
	if entry != null and _fixed_points.has(key[0]) and is_instance_valid(building):
		var updated_key := _shared_visit_key(key[0], building, entry.preferences, entry.fare_budget)
		await _find_visit(key[0], building, entry.preferences, entry.fare_budget, null, request)
		if updated_key != key and request_is_current(request):
			var updated: SharedVisit = _shared_visits.get(updated_key)
			if updated != null:
				updated.uses = maxi(updated.uses, entry.uses)
				updated.used_for_shopping_or_visits = updated.used_for_shopping_or_visits or entry.used_for_shopping_or_visits
				_shared_visits.erase(key)


func record_shared_visit(visit: Visit, shopping_or_visit: bool) -> void:
	var key := visit.shared_key
	var entry: SharedVisit = _shared_visits.get(key)
	if entry != null:
		entry.uses = mini(FREQUENT_VISIT_USES, entry.uses + 1)
		entry.used_for_shopping_or_visits = entry.used_for_shopping_or_visits or shopping_or_visit
		# Conserva primero los trayectos que se realizan de verdad.
		_shared_visits.erase(key)
		_shared_visits[key] = entry


func save_frequent_visits(saves: Node, indices: Dictionary, route_ids: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for key in _shared_visits:
		var entry := _shared_visits[key]
		if entry.uses < 1 or not entry.used_for_shopping_or_visits or entry.visit == null \
				or not indices.has(entry.visit.building) or not _shared_visit_is_current(key, entry):
			continue
		var preferences := entry.preferences
		result.append({
			"origin": saves.vector_data(entry.visit.origin),
			"destination": indices[entry.visit.building],
			"walking": preferences.walking if preferences != null else MAX_PREFERENCE,
			"tram": preferences.tram if preferences != null else MAX_PREFERENCE,
			"fare_budget": clampi(entry.fare_budget, -1, TramLine.MAX_FARE),
			"uses": entry.uses,
			"route": entry.visit.save_route(saves, route_ids),
		})
	return result


func restore_frequent_visits(saves: Node, records: Array[Dictionary], buildings: Array, trams: Dictionary, restored_paths: Dictionary) -> void:
	for record in records:
		var start: Vector2 = saves.read_vector(record.origin)
		var building: Polygon2D = buildings[int(record.destination)]
		if not _fixed_points.has(start):
			continue
		var visit := Visit.restore_route(saves, record.route, start, building, trams, restored_paths)
		if not commute_leg_is_passable(visit):
			continue
		var preferences := TransportPreferences.new(int(record.walking), int(record.tram))
		var budget := int(record.fare_budget)
		if visit.tram != null and visit.tram.fare > budget:
			continue
		var key := _shared_visit_key(start, building, preferences, budget)
		visit.shared_key = key
		var entry := SharedVisit.new()
		entry.visit = visit
		entry.revision = revision
		entry.network_revision = commute_network_revision
		entry.uses = int(record.get("uses", FREQUENT_VISIT_USES))
		entry.used_for_shopping_or_visits = true
		entry.fare_budget = budget
		entry.preferences = preferences
		_shared_visits[key] = entry


func _collect_path_tasks() -> void:
	for worker in _path_workers:
		if worker.task_id < 0 or not WorkerThreadPool.is_task_completed(worker.task_id):
			continue
		WorkerThreadPool.wait_for_task_completion(worker.task_id)
		worker.task_id = -1
		_complete_path_job(worker.job, worker.points)
		worker.job = null


func _forget_path_job(job: PathJob) -> void:
	var key := Vector4(job.start.x, job.start.y, job.end.x, job.end.y)
	if _path_jobs.get(key) == job:
		_path_jobs.erase(key)


func _complete_path_job(job: PathJob, points: PackedVector2Array) -> void:
	job.points = points
	_completed_path_jobs[job] = true


func _deliver_path_results() -> void:
	for delivered in MAX_REQUESTS_PER_FRAME:
		if _completed_path_jobs.is_empty() or (delivered > 0 and Time.get_ticks_usec() >= _route_deadline):
			return
		var job: PathJob
		for completed: PathJob in _completed_path_jobs:
			job = completed
			break
		var request := job.requests[job.result_index]
		job.requests[job.result_index] = null
		job.result_index += 1
		if job.result_index == job.requests.size():
			_completed_path_jobs.erase(job)
			_forget_path_job(job)
		var resident_id := request.resident_id
		if _suspended_requests.get(resident_id) == request:
			request.path_result = job.points
			_enqueue_route_callback(resident_id, _resume_route_request.bind(request))


func finish_path_tasks() -> void:
	for worker in _path_workers:
		if worker.task_id >= 0:
			WorkerThreadPool.wait_for_task_completion(worker.task_id)
	_path_workers.clear()
	_path_jobs.clear()
	_waiting_path_jobs.clear()
	_completed_path_jobs.clear()


func _available_path_worker() -> PathWorker:
	for worker in _path_workers:
		if worker.task_id < 0:
			return worker
	if _path_workers.size() == MAX_PATH_WORKERS:
		return null
	var worker := PathWorker.new()
	worker.solver = get_script().new(0.0, 0.0, _walking_region_size)
	_path_workers.append(worker)
	return worker


func _dispatch_path_jobs() -> void:
	# Las solicitudes esperan hasta que haya un hilo libre, sin reanudarse cada fotograma.
	for dispatched in MAX_REQUESTS_PER_FRAME:
		if _waiting_path_jobs.is_empty() or (dispatched > 0 and Time.get_ticks_usec() >= _route_deadline):
			return
		var worker := _available_path_worker()
		if worker == null:
			return
		var job: PathJob
		for waiting: PathJob in _waiting_path_jobs:
			job = waiting
			break
		if job.geometry_revision == _geometry_revision:
			while job.dispatch_index < job.requests.size() and not request_is_current(job.requests[job.dispatch_index]):
				job.dispatch_index += 1
				if Time.get_ticks_usec() >= _route_deadline:
					return
		_waiting_path_jobs.erase(job)
		if job.geometry_revision != _geometry_revision or job.dispatch_index == job.requests.size():
			_forget_path_job(job)
			_complete_path_job(job, PackedVector2Array())
			continue
		if worker.geometry_revision != _geometry_revision:
			if _navigation_snapshot == null or _navigation_snapshot.revision != _geometry_revision:
				_navigation_snapshot = NavigationSnapshot.new(
					_geometry_revision, bounds, _obstacles, _obstacles_by_cell, _geometry_changes)
			# Cada solver conserva sus índices de búsqueda y comparte la geometría publicada.
			worker.solver.bounds = _navigation_snapshot.bounds
			worker.solver._obstacles = _navigation_snapshot.obstacles
			worker.solver._obstacles_by_cell = _navigation_snapshot.obstacles_by_cell
			worker.solver._geometry_changes = _navigation_snapshot.changes
			worker.solver._geometry_revision = _navigation_snapshot.revision
			worker.geometry_revision = _geometry_revision
		worker.job = job
		worker.task_id = WorkerThreadPool.add_task(worker.solve.bind(job.start, job.end))


func _find_threaded_path(start: Vector2, end: Vector2, request: RouteRequest) -> PackedVector2Array:
	if not request_is_current(request):
		return PackedVector2Array()
	var key := Vector4(start.x, start.y, end.x, end.y)
	var job: PathJob = _path_jobs.get(key)
	# Quienes salen por la misma puerta pueden estar evaluando el mismo destino.
	if job == null or job.geometry_revision != _geometry_revision:
		if route_measurement:
			route_measurements.path_jobs += 1
		job = PathJob.new()
		job.start = start
		job.end = end
		job.geometry_revision = _geometry_revision
		_path_jobs[key] = job
		_waiting_path_jobs[job] = true
	elif _completed_path_jobs.has(job):
		return job.points
	job.requests.append(request)
	_suspended_requests[request.resident_id] = request
	await request.resumed
	if not request_is_current(request):
		return PackedVector2Array()
	return request.path_result


static func access_point(building: Polygon2D, offset := ACCESS_OFFSET) -> Vector2:
	return (building.get_node("Entrance") as Polygon2D).to_global(offset)


static func access_area(location: Vector2, entrance_turns: int) -> Rect2:
	var transform := Transform2D(entrance_turns * PI / 2.0, location)
	return transform * ACCESS_AREA


func add_building(building: Polygon2D, footprint: Rect2, entrance_open := true) -> void:
	_buildings.append(building)
	if not _buildings_by_color.has(building.color):
		_buildings_by_color[building.color] = []
	_buildings_by_color[building.color].append(building)
	var obstacle := clearance_rect(footprint)
	_obstacles.append(obstacle)
	_update_obstacle_cells(obstacle, true)
	if entrance_open:
		_register_fixed_point(access_point(building))
		_index_service_building(building, true)
	else:
		_closed_buildings[building] = true
	_record_geometry_change(obstacle, true)


func remove_building(building: Polygon2D) -> void:
	var index := _buildings.find(building)
	if index == -1:
		return
	_door_exit_frames.erase(building)
	_buildings.remove_at(index)
	var same_color := _buildings_by_color[building.color]
	same_color.erase(building)
	if same_color.is_empty():
		_buildings_by_color.erase(building.color)
	var removed := _obstacles[index]
	_update_obstacle_cells(removed, false)
	_obstacles.remove_at(index)
	_record_geometry_change(removed, false)
	if _removed_obstacles.size() >= 256:
		_removed_obstacles.clear()
		_forgotten_removal_revision = revision
	_removed_obstacles[removed] = revision
	if not _closed_buildings.erase(building):
		_unregister_fixed_point(access_point(building))
		_index_service_building(building, false)


func close_building_entrance(building: Polygon2D) -> void:
	if _closed_buildings.has(building):
		return
	_closed_buildings[building] = true
	_unregister_fixed_point(access_point(building))
	_index_service_building(building, false)
	revision += 1


func open_building_entrance(building: Polygon2D) -> void:
	if not _closed_buildings.erase(building):
		return
	_register_fixed_point(access_point(building))
	_index_service_building(building, true)
	revision += 1


func _index_service_building(building: Polygon2D, adding: bool) -> void:
	var serves_work: bool = building.module_job_capacity() > 0
	if not serves_work:
		return
	var cell := Vector2i((access_point(building) / SERVICE_CELL_SIZE).floor())
	if adding:
		_building_order[building] = _next_building_order
		_next_building_order += 1
	else:
		_building_order.erase(building)
	if not adding:
		var service: ServiceQueue = _employment_services.get(building)
		if service != null:
			service.job_opening_changed.disconnect(_update_job_opening.bind(building))
			_employment_services.erase(building)
			_index_service_cell(_work_cells, cell, building, false)


func _index_service_cell(cells: Dictionary, cell: Vector2i, building: Polygon2D, adding: bool) -> void:
	if adding:
		if not cells.has(cell):
			cells[cell] = {}
		cells[cell][building] = true
	elif cells.has(cell):
		cells[cell].erase(building)
		if cells[cell].is_empty():
			cells.erase(cell)


func refresh_employment_service(building: Polygon2D) -> void:
	var service: ServiceQueue = building.employment_service()
	var previous: ServiceQueue = _employment_services.get(building)
	if service == previous:
		return
	if previous != null:
		previous.job_opening_changed.disconnect(_update_job_opening.bind(building))
		_employment_services.erase(building)
	if service != null:
		_employment_services[building] = service
		service.job_opening_changed.connect(_update_job_opening.bind(building))
	_update_job_opening(building)


func has_job_openings() -> bool:
	return not _work_cells.is_empty()


func _update_job_opening(building: Polygon2D) -> void:
	var service: ServiceQueue = _employment_services.get(building)
	var cell := Vector2i((access_point(building) / SERVICE_CELL_SIZE).floor())
	_index_service_cell(_work_cells, cell, building,
		service != null and service.has_job_opening())


func add_tram_line(line: TramLine) -> void:
	_tram_lines.append(line)
	line.fare_changed.connect(_on_tram_fare_changed)
	for stop in line.stop_count():
		_register_fixed_point(line.stop_position(stop))
	revision += 1
	commute_network_revision += 1


func remove_tram_line(line: TramLine) -> void:
	if not _tram_lines.has(line):
		return
	_tram_lines.erase(line)
	line.fare_changed.disconnect(_on_tram_fare_changed)
	for stop in line.stop_count():
		_unregister_fixed_point(line.stop_position(stop))
	revision += 1
	commute_network_revision += 1


func _on_tram_fare_changed() -> void:
	_fare_revision += 1
	commute_network_revision += 1


func commute_leg_is_current(leg: Visit, checked_revision: int, preferences: TransportPreferences) -> bool:
	if checked_revision < _forgotten_removal_revision or not commute_leg_is_passable(leg):
		return false
	var target := access_point(leg.building)
	for area: Rect2 in _removed_obstacles:
		if _removed_obstacles[area] > checked_revision and _removal_may_improve_commute(leg, target, area, preferences):
			return false
	return true


func commute_leg_is_passable(leg: Visit) -> bool:
	if not is_instance_valid(leg.building) or not _buildings.has(leg.building) or _closed_buildings.has(leg.building):
		return false
	var target := access_point(leg.building)
	var points := leg.points if leg.tram == null else leg.after_tram
	if points.is_empty() or points.last() != target:
		return false
	if leg.tram == null:
		if not walking_route_is_passable(leg.origin, leg.points):
			return false
	else:
		if not _tram_lines.has(leg.tram) or not walking_route_is_passable(leg.origin, leg.points) \
				or leg.points.is_empty() or leg.points.last() != leg.tram.stop_position(leg.boarding_stop) \
				or not walking_route_is_passable(leg.tram.stop_position(leg.alighting_stop), leg.after_tram):
			return false
	return true


func _removal_may_improve_commute(leg: Visit, target: Vector2, area: Rect2, preferences: TransportPreferences) -> bool:
	var walking_score := float(MAX_PREFERENCE - preferences.walking)
	var tram_score := float(MAX_PREFERENCE - preferences.tram)
	var score := leg.travel_time + (walking_score if leg.tram == null else tram_score)
	var start_to_area := leg.origin.distance_to(leg.origin.clamp(area.position, area.end))
	var end_to_area := target.distance_to(target.clamp(area.position, area.end))
	if (start_to_area + end_to_area) / WALK_SPEED + walking_score < score:
		return true
	for line in _tram_lines:
		for boarding in line.stop_count():
			var board := line.stop_position(boarding)
			var access := leg.origin.distance_to(board)
			var access_via_area := start_to_area + board.distance_to(board.clamp(area.position, area.end))
			for alighting in line.stop_count():
				if boarding == alighting:
					continue
				var alight := line.stop_position(alighting)
				var exit := alight.distance_to(target)
				var exit_via_area := end_to_area + alight.distance_to(alight.clamp(area.position, area.end))
				var walking := minf(access_via_area + exit, access + exit_via_area)
				var ride := board.distance_to(alight) / TramLine.SPEED
				if walking / WALK_SPEED + ride + tram_score < score:
					return true
	return false


func preferred_commute_fare(leg: Visit, preferences: TransportPreferences, request: RouteRequest) -> int:
	if _tram_lines.is_empty():
		return 0
	var unrestricted := await find_requested_visit(leg.origin, leg.building, preferences, TramLine.MAX_FARE, request)
	return unrestricted.tram.fare if unrestricted != null and unrestricted.tram != null else 0


func add_street(street: PedestrianStreet) -> void:
	_streets.append(street)
	_update_street_segments()


func remove_street(street: PedestrianStreet) -> void:
	_streets.erase(street)
	_update_street_segments()


func _update_street_segments() -> void:
	_street_segments.clear()
	_street_segments_by_cell.clear()
	var radius := PedestrianStreet.STREET_WIDTH / 2.0
	for street in _streets:
		var points := street.segments()
		for index in range(1, points.size()):
			var start := points[index - 1]
			var end := points[index]
			var segment := PackedVector2Array([start, end])
			_street_segments.append(segment)
			var margin := Vector2.ONE * radius
			var first := _street_cell(start.min(end) - margin)
			var last := _street_cell(start.max(end) + margin)
			for y in range(first.y, last.y + 1):
				for x in range(first.x, last.x + 1):
					var cell := Vector2i(x, y)
					var area := Rect2(Vector2(cell) * STREET_CELL_SIZE, Vector2.ONE * STREET_CELL_SIZE)
					if not segment_intersects_area(start, end, area.grow(radius)):
						continue
					if not _street_segments_by_cell.has(cell):
						_street_segments_by_cell[cell] = []
					_street_segments_by_cell[cell].append(segment)


func _street_cell(point: Vector2) -> Vector2i:
	return Vector2i((point / STREET_CELL_SIZE).floor())

func street_near(point: Vector2, distance_limit: float) -> PedestrianStreet:
	var closest: PedestrianStreet
	for street in _streets:
		var distance := street.distance_to_street(point)
		if distance < distance_limit:
			distance_limit = distance
			closest = street
	return closest


func street_intersects(area: Rect2) -> bool:
	var interior := area.grow(-EDGE_TOLERANCE)
	for segment in _street_segments:
		if segment_intersects_area(segment[0], segment[1], interior):
			return true
	return false


func walking_speed(position: Vector2) -> float:
	var cell := _street_cell(position)
	if not _street_segments_by_cell.has(cell):
		return WALK_SPEED
	var radius := PedestrianStreet.STREET_WIDTH / 2.0
	for segment: PackedVector2Array in _street_segments_by_cell[cell]:
		var nearest := Geometry2D.get_closest_point_to_segment(position, segment[0], segment[1])
		if position.distance_squared_to(nearest) <= radius * radius:
			return STREET_SPEED
	return WALK_SPEED

func is_clear_of_street_cells(start: Vector2, end: Vector2) -> bool:
	var area := Rect2(start, end - start).abs()
	var first := _street_cell(area.position)
	var last := _street_cell(area.end)
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			if _street_segments_by_cell.has(Vector2i(x, y)):
				return false
	return true


func _record_geometry_change(area: Rect2, added: bool) -> void:
	_advance_geometry_revision()
	_geometry_changes[_geometry_revision] = GeometryChange.new(area, added)
	_geometry_changes.erase(_geometry_revision - MAX_GEOMETRY_CHANGES)


func _advance_geometry_revision() -> void:
	_geometry_revision += 1
	revision += 1
	_destination_approaches.clear()


func _has_geometry_history(since: int) -> bool:
	return since == _geometry_revision or _geometry_changes.has(since + 1)


func walking_route_is_passable(start: Vector2, points: RoutePoints, next_point: int = 0) -> bool:
	if not is_walkable(start):
		return false
	for index in range(next_point, points.size()):
		var point := points.point_at(index)
		if not is_walkable(point) or not _segment_is_clear(start, point):
			return false
		start = point
	return true


func can_keep_walking_visit(visit: Visit, position: Vector2, waypoint: int) -> bool:
	return visit.tram == null and is_instance_valid(visit.building) \
			and _buildings.has(visit.building) and not _closed_buildings.has(visit.building) \
			and walking_route_is_passable(position, visit.points, waypoint)


func _register_fixed_point(point: Vector2) -> void:
	var references: int = _fixed_points.get(point, 0)
	_fixed_points[point] = references + 1


func _unregister_fixed_point(point: Vector2) -> void:
	var references: int = _fixed_points[point]
	if references > 1:
		_fixed_points[point] = references - 1
		return
	_fixed_points.erase(point)
	for key: Vector4 in _walking_paths.keys():
		if Vector2(key.x, key.y) == point or Vector2(key.z, key.w) == point:
			_erase_walking_path(key)
	for key in _shared_visits.keys():
		var building := instance_from_id(key[1]) as Polygon2D
		if key[0] == point or not is_instance_valid(building) or access_point(building) == point:
			_shared_visits.erase(key)


func clearance_rect(footprint: Rect2) -> Rect2:
	return footprint.grow(_clearance)


func snap_to_obstacle_edge(point: Vector2, fallback: Vector2, snap_distance: float) -> Vector2:
	var nearest := fallback
	var best_distance := snap_distance
	for obstacle in _obstacles:
		var corners := _rect_corners(obstacle)
		for index in corners.size():
			var next := (index + 1) % corners.size()
			var edge_point := Geometry2D.get_closest_point_to_segment(point, corners[index], corners[next])
			var distance := point.distance_to(edge_point)
			if distance <= best_distance and is_walkable(edge_point):
				nearest = edge_point
				best_distance = distance
	return nearest


func is_walkable(point: Vector2) -> bool:
	if point != point.clamp(bounds.position, bounds.end):
		return false
	for obstacle: Rect2 in _obstacles_by_cell.get(_obstacle_cell(point), []):
		if obstacle.grow(-EDGE_TOLERANCE).has_point(point):
			return false
	return true


func find_random_visit(start: Vector2, color: Color, home: Polygon2D, preferences: TransportPreferences = null, fare_budget := 0, request: RouteRequest = null) -> Visit:
	return await _plan_nearby_visit(start, color, home, preferences, fare_budget, request)


func _plan_nearby_visit(start: Vector2, color: Color, home: Polygon2D, preferences: TransportPreferences,
		fare_budget: int, request: RouteRequest, shopping_units := 0) -> Visit:
	var nearest: Array[Polygon2D] = []
	var distances: Array[float] = []
	var selection_revision := revision
	var buildings: Array = _buildings_by_color.get(color, [])
	for index in buildings.size():
		if not await _route_checkpoint(request) or revision != selection_revision:
			return null
		var building: Polygon2D = buildings[index]
		if building == home or _closed_buildings.has(building):
			continue
		if shopping_units > 0 and _available_shop_service(building, shopping_units) == null:
			continue
		var distance := start.distance_squared_to(access_point(building))
		var position := distances.bsearch(distance, false)
		if position >= NEARBY_DESTINATION_COUNT:
			continue
		distances.insert(position, distance)
		nearest.insert(position, building)
		if nearest.size() > NEARBY_DESTINATION_COUNT:
			distances.pop_back()
			nearest.pop_back()
	if nearest.is_empty():
		return null
	var destination: Polygon2D = nearest.pick_random()
	var trip := await _evaluate_round_trip(start, destination, home, preferences, fare_budget, null, request)
	if trip.is_empty() or revision != selection_revision or not request_is_current(request):
		return null
	var visit := trip[0]
	if shopping_units > 0:
		var service := _available_shop_service(destination, shopping_units)
		if service == null or not service.try_reserve(request.resident_id):
			return null
		visit.service = service
	return visit


func _available_shop_service(building: Polygon2D, units: int) -> ServiceQueue:
	if int(building.get("inventory")) < units:
		return null
	var service := building.get("service") as ServiceQueue
	return service if service != null and service.has_available_place() else null


func reserve_shopping_visit(start: Vector2, home: Polygon2D, preferences: TransportPreferences,
		fare_budget: int, request: RouteRequest, units: int) -> Visit:
	return await _plan_nearby_visit(start, FOOD_COLOR, home, preferences, fare_budget, request, units)


func find_job_visit(
	start: Vector2,
	home: Polygon2D,
	preferences: TransportPreferences,
	fare_budget: int,
	request: RouteRequest,
	current_workplace: Polygon2D = null,
	current_travel_time := INF,
) -> Visit:
	if provisional_routes:
		return await _find_estimated_job_visit(start, home, preferences, fare_budget,
			request, current_workplace, current_travel_time)
	var candidates: Array[ServiceCandidate] = []
	var fastest := WALK_SPEED
	for tram in _tram_lines:
		if tram.fare <= fare_budget and tram.stop_count() >= 2:
			fastest = maxf(fastest, TramLine.SPEED)
			break
	var home_access := access_point(home)
	var cells := _work_cells
	var pending_cells: Array[ServiceCell] = []
	for coordinate: Vector2i in cells.keys():
		if not await _route_checkpoint(request):
			return null
		var cell := ServiceCell.new()
		cell.coordinate = coordinate
		var area := Rect2(Vector2(coordinate) * SERVICE_CELL_SIZE, Vector2.ONE * SERVICE_CELL_SIZE)
		var outbound_distance := start.distance_to(start.clamp(area.position, area.end))
		var return_distance := home_access.distance_to(home_access.clamp(area.position, area.end))
		cell.lower_bound = (outbound_distance + return_distance) / fastest
		if cell.lower_bound <= current_travel_time + 0.001:
			pending_cells.append(cell)
	pending_cells.sort_custom(func(a: ServiceCell, b: ServiceCell) -> bool:
		return a.lower_bound > b.lower_bound
	)

	var best: Visit
	var best_distance := current_travel_time
	var best_order := 0
	var boarding := TramAccess.new()
	while not pending_cells.is_empty() or not candidates.is_empty():
		var next_cell: ServiceCell = pending_cells.back() if not pending_cells.is_empty() else null
		var next_candidate: ServiceCandidate = candidates[0] if not candidates.is_empty() else null
		if next_cell != null and (next_candidate == null or next_cell.lower_bound <= next_candidate.lower_bound):
			if next_cell.lower_bound > best_distance + 0.001:
				break
			pending_cells.pop_back()
			if not cells.has(next_cell.coordinate):
				continue
			for building: Polygon2D in cells[next_cell.coordinate]:
				if building == current_workplace:
					continue
				var candidate := _service_candidate(building, start, home_access, fastest)
				if candidate != null:
					_push_service_candidate(candidates, candidate)
			if not await _route_checkpoint(request):
				return null
			continue
		var candidate := _pop_service_candidate(candidates)
		if candidate.lower_bound > best_distance + 0.001:
			break
		var trip: Array[Visit] = await _evaluate_round_trip(start, candidate.building, home, preferences, fare_budget, boarding, request)
		if not request_is_current(request):
			return null
		if trip.is_empty() or not candidate.service.has_available_place() \
				or not candidate.service.has_job_opening():
			continue
		var outbound: Visit = trip[0]
		var inbound: Visit = trip[1]
		var distance := outbound.travel_time + inbound.travel_time
		if distance < best_distance or (best != null and distance == best_distance and candidate.order < best_order):
			best_distance = distance
			best_order = candidate.order
			outbound.service = candidate.service
			outbound.return_visit = inbound
			best = outbound
	if request_is_current(request) and best != null and best.service.has_job_opening():
		return best
	return null


func _find_estimated_job_visit(start: Vector2, home: Polygon2D,
		preferences: TransportPreferences, fare_budget: int, request: RouteRequest,
		current_workplace: Polygon2D, current_travel_time: float) -> Visit:
	var fastest := WALK_SPEED
	for tram in _tram_lines:
		if tram.fare <= fare_budget and tram.stop_count() >= 2:
			fastest = maxf(fastest, TramLine.SPEED)
			break
	var home_access := access_point(home)
	var cells := _work_cells
	var best: ServiceCandidate
	var limit := current_travel_time
	for coordinate: Vector2i in cells.keys():
		if not await _route_checkpoint(request):
			return null
		if not cells.has(coordinate):
			continue
		var area := Rect2(Vector2(coordinate) * SERVICE_CELL_SIZE, Vector2.ONE * SERVICE_CELL_SIZE)
		var bound := start.distance_to(start.clamp(area.position, area.end))
		bound += home_access.distance_to(home_access.clamp(area.position, area.end))
		if bound / fastest > limit:
			continue
		for building: Polygon2D in cells[coordinate]:
			if building == current_workplace:
				continue
			var candidate := _service_candidate(building, start, home_access, fastest)
			if candidate == null or candidate.lower_bound > limit:
				continue
			var key := _shared_visit_key(start, building, preferences, fare_budget)
			key.append(home_access)
			key.append(_fare_revision)
			if _failed_service_targets.get(key, -1) == revision:
				continue
			if best == null or _service_candidate_before(candidate, best):
				best = candidate
				limit = candidate.lower_bound
	if best == null:
		return null
	var trip := await _evaluate_round_trip(start, best.building, home, preferences, fare_budget, null, request)
	if not request_is_current(request):
		return null
	if trip.is_empty():
		var key := _shared_visit_key(start, best.building, preferences, fare_budget)
		key.append(home_access)
		key.append(_fare_revision)
		if _failed_service_targets.size() >= MAX_SHARED_VISITS:
			_failed_service_targets.clear()
		_failed_service_targets[key] = revision
		return null
	if trip[0].travel_time + trip[1].travel_time > current_travel_time:
		return null
	var visit := trip[0]
	if not best.service.has_job_opening() or not best.service.has_available_place():
		return null
	visit.return_visit = trip[1]
	visit.service = best.service
	return visit


func plan_workplace_visit(start: Vector2, workplace: Polygon2D, home: Polygon2D, preferences: TransportPreferences, fare_budget: int, request: RouteRequest) -> Visit:
	var service: ServiceQueue = workplace.employment_service()
	var boarding := TramAccess.new()
	var trip := await _evaluate_round_trip(start, workplace, home, preferences, fare_budget, boarding, request)
	if trip.is_empty() or not request_is_current(request):
		return null
	var visit := trip[0]
	visit.service = service
	visit.return_visit = trip[1]
	return visit


func _service_candidate(building: Polygon2D, start: Vector2, home: Vector2, fastest: float) -> ServiceCandidate:
	var service: ServiceQueue = building.employment_service()
	if service == null or not service.has_available_place() or not service.has_job_opening():
		return null
	var candidate := ServiceCandidate.new()
	candidate.building = building
	candidate.service = service
	candidate.order = _building_order[building]
	var access := access_point(building)
	candidate.lower_bound = (start.distance_to(access) + access.distance_to(home)) / fastest
	return candidate


func _push_service_candidate(candidates: Array[ServiceCandidate], candidate: ServiceCandidate) -> void:
	var index := candidates.size()
	candidates.append(candidate)
	while index > 0:
		var parent := (index - 1) / 2
		if not _service_candidate_before(candidate, candidates[parent]):
			break
		candidates[index] = candidates[parent]
		index = parent
	candidates[index] = candidate


func _pop_service_candidate(candidates: Array[ServiceCandidate]) -> ServiceCandidate:
	var first := candidates[0]
	var last: ServiceCandidate = candidates.pop_back()
	if candidates.is_empty():
		return first
	var index := 0
	var child := 1
	while child < candidates.size():
		var right := child + 1
		if right < candidates.size() and _service_candidate_before(candidates[right], candidates[child]):
			child = right
		if not _service_candidate_before(candidates[child], last):
			break
		candidates[index] = candidates[child]
		index = child
		child = index * 2 + 1
	candidates[index] = last
	return first


func _service_candidate_before(a: ServiceCandidate, b: ServiceCandidate) -> bool:
	if a.lower_bound != b.lower_bound:
		return a.lower_bound < b.lower_bound
	return a.order < b.order


func _walking_time(start: Vector2, points: RoutePoints) -> float:
	if points.duration >= 0.0:
		return points.duration
	var duration := 0.0
	for index in points.size():
		var point := points.point_at(index)
		duration += start.distance_to(point) / WALK_SPEED
		start = point
	return duration


func _measure_walking_time(start: Vector2, points: PackedVector2Array) -> float:
	var duration := 0.0
	for point in points:
		duration += start.distance_to(point) / WALK_SPEED
		start = point
	return duration


func _evaluate_round_trip(start: Vector2, building: Polygon2D, home: Polygon2D, preferences: TransportPreferences, fare_budget: int, boarding: TramAccess, request: RouteRequest) -> Array[Visit]:
	if not await _route_checkpoint(request):
		return []
	var outbound := await _find_visit(start, building, preferences, fare_budget, boarding, request)
	if outbound == null or not await _route_checkpoint(request):
		return []
	var return_budget := fare_budget - (outbound.tram.fare if outbound.tram != null else 0)
	var inbound := await _find_visit(access_point(building), home, preferences, return_budget, null, request)
	if inbound == null:
		return []
	return [outbound, inbound]


func find_visit(start: Vector2, building: Polygon2D, preferences: TransportPreferences = null, fare_budget := 0, boarding: TramAccess = null) -> Visit:
	# Sin solicitud en cola, el cálculo se completa en esta llamada.
	var calculate := Callable(self, "_find_visit")
	return calculate.call(start, building, preferences, fare_budget, boarding, null)


func find_requested_visit(start: Vector2, building: Polygon2D, preferences: TransportPreferences, fare_budget: int, request: RouteRequest) -> Visit:
	return await _find_visit(start, building, preferences, fare_budget, null, request)


func _find_visit(start: Vector2, building: Polygon2D, preferences: TransportPreferences, fare_budget: int, boarding: TramAccess, request: RouteRequest) -> Visit:
	if not request_is_current(request) or not _buildings.has(building) or _closed_buildings.has(building):
		return null
	var destination := access_point(building)
	var key: Array = []
	if _fixed_points.has(start) and _fixed_points.has(destination):
		key = _shared_visit_key(start, building, preferences, fare_budget)
		var entry: SharedVisit = _shared_visits.get(key)
		if entry != null and _shared_visit_is_current(key, entry):
			_shared_visits.erase(key)
			_shared_visits[key] = entry
			return entry.visit.copy_route() if entry.visit != null else null
	var pending: PendingVisit
	if _group_pending_visits and request != null and not key.is_empty():
		pending = _pending_visits.get(key)
		if pending != null and request_is_current(pending.owner):
			if route_measurement:
				route_measurements.joined_visits += 1
			pending.waiting.append(request)
			_suspended_requests[request.resident_id] = request
			await request.resumed
			if not request_is_current(request):
				return null
			if pending.complete:
				return pending.visit.copy_route() if pending.visit != null else null
			# Si se canceló el cálculo original, el primero en despertar puede reemplazarlo.
			return await _find_visit(start, building, preferences, fare_budget, boarding, request)
		pending = PendingVisit.new()
		pending.owner = request
		_pending_visits[key] = pending
	var visit := await _find_trip(start, destination, preferences, fare_budget, boarding, request)
	if pending != null:
		if _pending_visits.get(key) == pending:
			_pending_visits.erase(key)
		pending.complete = request_is_current(request)
		pending.visit = visit
		for waiter in pending.waiting:
			if _suspended_requests.get(waiter.resident_id) == waiter:
				_enqueue_route_callback(waiter.resident_id, _resume_route_request.bind(waiter))
	if not request_is_current(request):
		return null
	if visit != null:
		visit.building = building
		visit.origin = start
		visit.shared_key = key
	if not key.is_empty():
		var entry: SharedVisit = _shared_visits.get(key)
		if entry == null:
			if _shared_visits.size() >= MAX_SHARED_VISITS:
				var oldest_key: Array = []
				for cached_key: Array in _shared_visits:
					oldest_key = cached_key
					break
				_shared_visits.erase(oldest_key)
			entry = SharedVisit.new()
		else:
			_shared_visits.erase(key)
		_shared_visits[key] = entry
		entry.visit = visit.copy_route() if visit != null else null
		entry.revision = revision
		entry.network_revision = commute_network_revision
		entry.preferences = preferences
		entry.fare_budget = fare_budget
	return visit


func _shared_visit_key(start: Vector2, building: Polygon2D, preferences: TransportPreferences, fare_budget: int) -> Array:
	var affordable_fare := -1
	for line in _tram_lines:
		if line.fare <= fare_budget:
			affordable_fare = maxi(affordable_fare, line.fare)
	var preference := preferences.tram - preferences.walking if preferences != null and affordable_fare >= 0 else 0
	return [start, building.get_instance_id(), preference, affordable_fare]


func _shared_visit_is_current(key: Array, entry: SharedVisit) -> bool:
	if entry.network_revision != commute_network_revision:
		return false
	if entry.revision == revision:
		return true
	var preferences := entry.preferences if entry.preferences != null else TransportPreferences.new(MAX_PREFERENCE, MAX_PREFERENCE)
	if entry.visit == null or not _fixed_points.has(key[0]):
		return false
	var usable := commute_leg_is_passable(entry.visit) if provisional_routes \
		else commute_leg_is_current(entry.visit, entry.revision, preferences)
	if not usable:
		return false
	entry.revision = revision
	return true


func find_migration_trip(start: Vector2, destination: Vector2, preferences: TransportPreferences, request: RouteRequest) -> Visit:
	return await _find_trip(start, destination, preferences, TramLine.MAX_FARE, null, request)


func _find_trip(start: Vector2, destination: Vector2, preferences: TransportPreferences, fare_budget: int, boarding: TramAccess, request: RouteRequest) -> Visit:
	if route_measurement:
		route_measurements.visits += 1
	if provisional_routes and request != null:
		return await _find_estimated_trip(start, destination, preferences, fare_budget, request)
	var visit := Visit.new()
	var walking := await _find_path(start, destination, request)
	if not request_is_current(request):
		return null
	if not walking.is_empty():
		visit.points = walking
		visit.travel_time = _walking_time(start, walking)

	# Una preferencia alta reduce la penalización, sin cambiar la duración real.
	var walking_penalty := MAX_PREFERENCE - preferences.walking if preferences != null else 0
	var tram_penalty := MAX_PREFERENCE - preferences.tram if preferences != null else 0
	var best_score := visit.travel_time + walking_penalty
	if boarding == null:
		boarding = TramAccess.new()
	if not boarding.evaluated:
		await _find_tram_access(start, fare_budget, boarding, request)
		if not request_is_current(request):
			return null
	var closest_tram := boarding.line
	if closest_tram != null:
		for alighting_stop in closest_tram.stop_count():
			if alighting_stop == boarding.stop:
				continue
			var arrival := closest_tram.stop_position(alighting_stop)
			var ride := closest_tram.travel_time(boarding.stop, alighting_stop)
			if boarding.duration + ride + arrival.distance_to(destination) / WALK_SPEED + tram_penalty >= best_score:
				continue
			var exit_path := await _find_path(arrival, destination, request)
			if not request_is_current(request):
				return null
			if exit_path.is_empty():
				continue
			var total := boarding.duration + ride + _walking_time(arrival, exit_path)
			var score := total + tram_penalty
			if score < best_score:
				best_score = score
				visit.travel_time = total
				visit.points = boarding.path
				visit.tram = closest_tram
				visit.boarding_stop = boarding.stop
				visit.alighting_stop = alighting_stop
				visit.after_tram = exit_path
	return visit if visit.travel_time < INF else null


func _find_estimated_trip(start: Vector2, destination: Vector2, preferences: TransportPreferences,
		fare_budget: int, request: RouteRequest) -> Visit:
	var preference := preferences.tram - preferences.walking if preferences != null else 0
	var best_score := start.distance_to(destination) / WALK_SPEED + preference
	var best_line: TramLine
	var board := -1
	var alight := -1
	for tram in _tram_lines:
		if tram.fare > fare_budget or tram.stop_count() < 2:
			continue
		var closest := 0
		var access := INF
		for stop in tram.stop_count():
			var distance := start.distance_to(tram.stop_position(stop)) / WALK_SPEED
			if distance < access:
				access = distance
				closest = stop
		for stop in tram.stop_count():
			if stop == closest:
				continue
			var score := access + tram.travel_time(closest, stop)
			score += tram.stop_position(stop).distance_to(destination) / WALK_SPEED
			if score < best_score:
				best_score = score
				best_line = tram
				board = closest
				alight = stop
		if not await _route_checkpoint(request):
			return null
	var visit := Visit.new()
	if best_line != null:
		var boarding := best_line.stop_position(board)
		var access_path := await _find_path(start, boarding, request)
		if not request_is_current(request):
			return null
		if not access_path.is_empty():
			var exit := best_line.stop_position(alight)
			var exit_path := await _find_path(exit, destination, request)
			if not request_is_current(request):
				return null
			if not exit_path.is_empty():
				visit.points = access_path
				visit.tram = best_line
				visit.boarding_stop = board
				visit.alighting_stop = alight
				visit.after_tram = exit_path
				visit.travel_time = _walking_time(start, access_path) + best_line.travel_time(board, alight) \
					+ _walking_time(exit, exit_path)
				return visit
	var walking := await _find_path(start, destination, request)
	if not request_is_current(request) or walking.is_empty():
		return null
	visit.points = walking
	visit.travel_time = _walking_time(start, walking)
	return visit


func _find_tram_access(start: Vector2, fare_budget: int, result: TramAccess, request: RouteRequest) -> void:
	result.evaluated = true
	for tram in _tram_lines:
		if tram.fare > fare_budget or tram.stop_count() < 2:
			continue
		for boarding_stop in tram.stop_count():
			var boarding := tram.stop_position(boarding_stop)
			if start.distance_to(boarding) / WALK_SPEED >= result.duration:
				continue
			var access_path := await _find_path(start, boarding, request)
			if not request_is_current(request):
				return
			if access_path.is_empty():
				continue
			var walk_to_stop := _walking_time(start, access_path)
			if walk_to_stop < result.duration:
				result.line = tram
				result.stop = boarding_stop
				result.path = access_path
				result.duration = walk_to_stop


func _reverse_path(start: Vector2, end: Vector2) -> bool:
	return start.x > end.x or (start.x == end.x and start.y > end.y)


func begin_trail_day() -> void:
	_trail_day += 1


func remember_walked_segment(start: Vector2, end: Vector2) -> void:
	if start.distance_squared_to(end) < MIN_TRAIL_LENGTH * MIN_TRAIL_LENGTH:
		return
	if _reverse_path(start, end):
		var first := end
		end = start
		start = first
	var cell := _trail_cell(start, end)
	if not _used_trails.has(cell):
		_used_trails[cell] = []
	var trails := _used_trails[cell]
	for trail: PackedVector2Array in trails:
		if trail[0].distance_squared_to(start) < 64.0 and trail[1].distance_squared_to(end) < 64.0:
			return
	if trails.size() == TRAILS_PER_CELL:
		return
	trails.append(PackedVector2Array([start, end]))


func remembered_trails() -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	for trails in _used_trails.values():
		result.append_array(trails)
	return result


func _trail_cell(start: Vector2, end: Vector2) -> Vector2i:
	return Vector2i(((start + end) / (2.0 * TRAIL_CELL_SIZE)).floor())


func _find_shared_path(start: Vector2, end: Vector2, reference_duration: float) -> PackedVector2Array:
	var best := PackedVector2Array()
	if _used_trails.is_empty() or start.distance_squared_to(end) < MIN_TRAIL_LENGTH * MIN_TRAIL_LENGTH:
		return best
	var cell := _trail_cell(start, end)
	var max_duration := reference_duration * MAX_TRAIL_DETOUR
	var shared_distance := start.distance_to(end) * 0.5
	for y in range(cell.y - 1, cell.y + 2):
		for x in range(cell.x - 1, cell.x + 2):
			var trails: Array = _used_trails.get(Vector2i(x, y), [])
			for trail: PackedVector2Array in trails:
				var entry := Geometry2D.get_closest_point_to_segment(start, trail[0], trail[1])
				var exit := Geometry2D.get_closest_point_to_segment(end, trail[0], trail[1])
				var overlap := entry.distance_to(exit)
				if overlap < shared_distance:
					continue
				if (start.distance_to(entry) + overlap + exit.distance_to(end)) / WALK_SPEED > max_duration:
					continue
				var points := PackedVector2Array([start])
				for point in [entry, exit, end]:
					if not points[-1].is_equal_approx(point):
						points.append(point)
				points[-1] = end
				var duration := _measure_walking_time(start, points)
				if duration > max_duration:
					continue
				var clear := true
				for index in range(1, points.size()):
					if not _segment_is_clear(points[index - 1], points[index]):
						clear = false
						break
				if clear:
					best = points
					max_duration = duration
	return best


func find_path(start: Vector2, end: Vector2) -> PackedVector2Array:
	var calculate := Callable(self, "_find_path")
	var path: RoutePoints = calculate.call(start, end, null, false)
	return path.to_packed()


func _erase_walking_path(key: Vector4) -> void:
	var entry: WalkingPath = _walking_paths.get(key)
	if entry != null:
		_walking_cache_bytes -= entry.byte_cost()
		_walking_paths.erase(key)


func _remember_walking_path(key: Vector4, entry: WalkingPath) -> void:
	if _walking_cache_budget == 0:
		_walking_cache_budget = WALKING_CACHE_BUDGET
		if OS.get_memory_info().get("available", 0) >= WALKING_CACHE_EXTRA_RAM_THRESHOLD:
			_walking_cache_budget *= 2
	var bytes := entry.byte_cost()
	if bytes > _walking_cache_budget:
		return
	while _walking_cache_bytes + bytes > _walking_cache_budget:
		var oldest: Vector4
		for cached_key: Vector4 in _walking_paths:
			oldest = cached_key
			break
		_erase_walking_path(oldest)
	_walking_paths[key] = entry
	_walking_cache_bytes += bytes


func _find_path(start: Vector2, end: Vector2, request: RouteRequest, skip_origin := true) -> RoutePoints:
	var skip := int(skip_origin)
	if not _fixed_points.has(start) or not _fixed_points.has(end):
		return RoutePoints.new(await _find_uncached_path(start, end, true, request), false, skip)

	# Guarda una única ruta para la ida y la vuelta, incluso si no hay conexión.
	var reverse := _reverse_path(start, end)
	var first := end if reverse else start
	var last := start if reverse else end
	var key := Vector4(first.x, first.y, last.x, last.y)
	var cached: WalkingPath = _walking_paths.get(key)
	if cached != null:
		_erase_walking_path(key)
		if not _cached_path_is_current(cached, first, last):
			cached = null
	if cached == null:
		var entry := WalkingPath.new()
		entry.points = _try_walked_trail(first, last)
		entry.uses_shared_trail = not entry.points.is_empty()
		if not entry.uses_shared_trail:
			entry.points = await _find_uncached_path(first, last, false, request)
			if not request_is_current(request):
				return RoutePoints.new()
		cached = _walking_paths.get(key)
		if cached == null:
			cached = entry
			cached.trail_day = _trail_day
		else:
			_erase_walking_path(key)
	cached.geometry_revision = _geometry_revision
	if _walking_region_size <= 0.0 and not cached.uses_shared_trail and not cached.points.is_empty() and not _used_trails.is_empty() and cached.trail_day != _trail_day:
		cached.trail_day = _trail_day
		if cached.duration < 0.0:
			cached.duration = _measure_walking_time(first, cached.points)
		var shared := _find_shared_path(first, last, cached.duration)
		if not shared.is_empty():
			cached.points = shared
			cached.duration = -1.0
			cached.uses_shared_trail = true
	if cached.duration < 0.0 and not cached.points.is_empty():
		cached.duration = _measure_walking_time(first, cached.points)
	_remember_walking_path(key, cached)
	return cached.view(reverse, skip)


func _cached_path_is_current(path: WalkingPath, start: Vector2, end: Vector2) -> bool:
	if not _has_geometry_history(path.geometry_revision):
		return false
	for version in range(path.geometry_revision + 1, _geometry_revision + 1):
		var change := _geometry_changes[version]
		if change.added:
			var interior := change.area.grow(-EDGE_TOLERANCE)
			for index in range(1, path.points.size()):
				if segment_intersects_area(path.points[index - 1], path.points[index], interior):
					return false
		elif path.points.is_empty():
			return false
		elif path.points.size() > 2:
			# Un atajo debe pasar por la zona liberada.
			var area := change.area
			var distance := start.distance_to(start.clamp(area.position, area.end))
			distance += end.distance_to(end.clamp(area.position, area.end))
			if distance < path.duration * WALK_SPEED + EDGE_TOLERANCE:
				return false
	return true


func _try_walked_trail(start: Vector2, end: Vector2) -> PackedVector2Array:
	if _walking_region_size > 0.0 or _used_trails.is_empty() or not bounds.has_point(start) or not bounds.has_point(end):
		return PackedVector2Array()
	return _find_shared_path(start, end, start.distance_to(end) / WALK_SPEED)


func _find_uncached_path(start: Vector2, end: Vector2, try_trails: bool, request: RouteRequest) -> PackedVector2Array:
	if not is_walkable(start) or not is_walkable(end):
		return PackedVector2Array()
	if try_trails:
		var shared := _try_walked_trail(start, end)
		if not shared.is_empty():
			return shared
	if _segment_is_clear(start, end):
		return PackedVector2Array([start, end])
	if request != null:
		if provisional_routes and _fixed_points.has(start) and _fixed_points.has(end):
			var reused := _reuse_destination_approach(start, end)
			if not reused.is_empty():
				if route_measurement:
					route_measurements.reused_approaches += 1
				return reused
			var points := await _find_threaded_path(end, start, request)
			if not request_is_current(request) or points.is_empty():
				return PackedVector2Array()
			_remember_destination_approach(start, points)
			points = points.duplicate()
			points.reverse()
			_remember_destination_approach(end, points)
			return points
		return await _find_threaded_path(start, end, request)
	return _find_obstacle_path(start, end)


func _remember_destination_approach(destination: Vector2, path: PackedVector2Array) -> void:
	if path.size() < 3 or path.size() > 64:
		return
	var approaches: Array = _destination_approaches.get(destination, [])
	for existing: PackedVector2Array in approaches:
		if existing == path:
			return
	if approaches.size() >= EXPERIMENT_APPROACHES:
		approaches.pop_front()
	if not _destination_approaches.has(destination) and _destination_approaches.size() >= EXPERIMENT_DESTINATIONS:
		_destination_approaches.erase(_destination_approaches.keys()[0])
	approaches.append(path)
	_destination_approaches[destination] = approaches


func _reuse_destination_approach(start: Vector2, end: Vector2) -> PackedVector2Array:
	var limit := start.distance_to(end) * EXPERIMENT_APPROACH_DETOUR
	var best := PackedVector2Array()
	for path: PackedVector2Array in _destination_approaches.get(end, []):
		var distance := 0.0
		for index in range(path.size() - 2, 0, -1):
			distance += path[index].distance_to(path[index + 1])
			if distance >= limit:
				break
			var connected := distance + start.distance_to(path[index])
			if connected >= limit or not _segment_is_clear(start, path[index]):
				continue
			limit = connected
			best = path.slice(index)
	if not best.is_empty():
		best.insert(0, start)
	return best


func _find_obstacle_path(start: Vector2, end: Vector2) -> PackedVector2Array:
	if _walking_region_size > 0.0:
		return _find_regional_walking_path(start, end)
	if _graph_revision != _geometry_revision:
		_update_graph()

	var nodes := _graph.get_point_ids()
	_graph.add_point(START_ID, start)
	_graph.add_point(ARRIVAL_ID, end)
	for id in nodes:
		var point := _graph.get_point_position(id)
		if _segment_is_clear(start, point):
			_graph.connect_points(START_ID, id)
		if _segment_is_clear(point, end):
			_graph.connect_points(id, ARRIVAL_ID)

	var path := _graph.get_point_path(START_ID, ARRIVAL_ID)
	_graph.remove_point(START_ID)
	_graph.remove_point(ARRIVAL_ID)
	return path


func _find_regional_walking_path(start: Vector2, end: Vector2) -> PackedVector2Array:
	if _graph_revision != _geometry_revision:
		_update_walking_regions()
	return _regional_search.find_path(start, end, bounds, EDGE_TOLERANCE, _segment_is_clear)


func _update_walking_regions() -> void:
	if _graph_revision < 0 or not _has_geometry_history(_graph_revision):
		_regional_search.reset(bounds)
	_regional_search.clear_visibility()
	for corner in _changed_navigation_corners():
		_regional_search.set_corner(corner, _navigation_corners.has(corner))
	_graph_revision = _geometry_revision


func _changed_navigation_corners() -> Array[Vector2]:
	var candidates: Dictionary[Vector2, bool] = {}
	if _graph_revision < 0 or not _has_geometry_history(_graph_revision):
		_navigation_corners.clear()
		for obstacle in _obstacles:
			for corner in _rect_corners(obstacle):
				candidates[corner] = true
	else:
		for version in range(_graph_revision + 1, _geometry_revision + 1):
			var area := _geometry_changes[version].area
			for corner in _rect_corners(area):
				candidates[corner] = true
			var first := _obstacle_cell(area.position)
			var last := _obstacle_cell(area.end)
			for y in range(first.y, last.y + 1):
				for x in range(first.x, last.x + 1):
					for obstacle: Rect2 in _obstacles_by_cell.get(Vector2i(x, y), []):
						for corner in _rect_corners(obstacle):
							if corner == corner.clamp(area.position, area.end):
								candidates[corner] = true

	var changed: Array[Vector2] = []
	for corner in candidates:
		var usable := false
		if is_walkable(corner):
			for obstacle: Rect2 in _obstacles_by_cell.get(_obstacle_cell(corner), []):
				if corner in _rect_corners(obstacle):
					usable = true
					break
		if usable == _navigation_corners.has(corner):
			continue
		if usable:
			_navigation_corners[corner] = true
		else:
			_navigation_corners.erase(corner)
		changed.append(corner)
	return changed


func _update_graph() -> void:
	var rebuild := _graph_revision < 0 or not _has_geometry_history(_graph_revision)
	if rebuild:
		_graph.clear()
		_graph_points.clear()
		_graph_segments.clear()
		_next_graph_point = 2
	var changed := _changed_navigation_corners()
	for point in changed:
		if _navigation_corners.has(point):
			continue
		var id := _graph_points[point]
		_graph_points.erase(point)
		for other: Vector2 in _graph_points:
			_index_graph_segment(id, point, _graph_points[other], other, false)
		_graph.remove_point(id)

	if not rebuild:
		var affected: Dictionary[Vector2i, bool] = {}
		for version in range(_graph_revision + 1, _geometry_revision + 1):
			var area := _geometry_changes[version].area.grow(-EDGE_TOLERANCE)
			_collect_affected_segments(area, affected)
		for pair in affected:
			_update_graph_segment(pair.x, pair.y)

	for point in changed:
		if not _navigation_corners.has(point):
			continue
		var id := _next_graph_point
		_next_graph_point += 1
		_graph.add_point(id, point)
		for other: Vector2 in _graph_points:
			var other_id := _graph_points[other]
			_index_graph_segment(id, point, other_id, other, true)
			if _segment_is_clear(point, other):
				_graph.connect_points(id, other_id)
		_graph_points[point] = id
	_graph_revision = _geometry_revision


func _update_graph_segment(first: int, second: int) -> void:
	var clear := _segment_is_clear(_graph.get_point_position(first), _graph.get_point_position(second))
	var connected := _graph.are_points_connected(first, second)
	if clear and not connected:
		_graph.connect_points(first, second)
	elif connected and not clear:
		_graph.disconnect_points(first, second)


func _index_graph_segment(first: int, start: Vector2, second: int, end: Vector2, adding: bool) -> void:
	var extent := (end - start).abs()
	var size := OBSTACLE_CELL_SIZE
	var level := 0
	while maxf(extent.x, extent.y) > size:
		size *= 2.0
		level += 1
	while _graph_segments.size() <= level:
		_graph_segments.append({})
	var cells := _graph_segments[level]
	var cell := Vector2i(((start + end) / (2.0 * size)).floor())
	var pair := Vector2i(mini(first, second), maxi(first, second))
	if adding:
		if not cells.has(cell):
			cells[cell] = {}
		cells[cell][pair] = true
	else:
		cells[cell].erase(pair)
		if cells[cell].is_empty():
			cells.erase(cell)


func _collect_affected_segments(area: Rect2, affected: Dictionary[Vector2i, bool]) -> void:
	var size := OBSTACLE_CELL_SIZE
	for cells in _graph_segments:
		# Si se cruza el área, su centro está a media celda o menos en cada eje.
		var search := area.grow(size * 0.5)
		var first := Vector2i((search.position / size).floor())
		var last := Vector2i((search.end / size).floor())
		for y in range(first.y, last.y + 1):
			for x in range(first.x, last.x + 1):
				for pair: Vector2i in cells.get(Vector2i(x, y), {}):
					if segment_intersects_area(_graph.get_point_position(pair.x), _graph.get_point_position(pair.y), area):
						affected[pair] = true
		size *= 2.0


func _obstacle_cell(point: Vector2) -> Vector2i:
	return Vector2i((point / OBSTACLE_CELL_SIZE).floor())


func _update_obstacle_cells(obstacle: Rect2, adding: bool) -> void:
	var bounds_rect := obstacle.abs()
	var first := _obstacle_cell(bounds_rect.position)
	var last := _obstacle_cell(bounds_rect.end)
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var cell := Vector2i(x, y)
			if adding:
				if not _obstacles_by_cell.has(cell):
					_obstacles_by_cell[cell] = []
				_obstacles_by_cell[cell].append(obstacle)
			else:
				var obstacles: Array = _obstacles_by_cell[cell]
				obstacles.erase(obstacle)
				if obstacles.is_empty():
					_obstacles_by_cell.erase(cell)


func _segment_is_clear(start: Vector2, end: Vector2) -> bool:
	var first := _obstacle_cell(start.min(end))
	var last := _obstacle_cell(start.max(end))
	if first == last:
		if not _obstacles_by_cell.has(first):
			return true
		for obstacle: Rect2 in _obstacles_by_cell[first]:
			if segment_intersects_area(start, end, obstacle.grow(-EDGE_TOLERANCE)):
				return false
		return true

	# Al recorrer solo las columnas que toca el segmento, un cruce de fila
	# puede repetir la celda del borde de la fila anterior.
	var cell_count := 1 + last.x - first.x + 2 * (last.y - first.y)
	if cell_count >= _obstacles.size():
		for obstacle in _obstacles:
			if segment_intersects_area(start, end, obstacle.grow(-EDGE_TOLERANCE)):
				return false
		return true

	_segment_obstacles_checked.clear()
	var top := start if start.y <= end.y else end
	var bottom := end if start.y <= end.y else start
	var row_start_x := top.x
	var slope := (bottom.x - top.x) / (bottom.y - top.y) if top.y != bottom.y else 0.0
	for y in range(first.y, last.y + 1):
		var row_end_x := bottom.x
		if y < last.y:
			row_end_x = top.x + ((y + 1) * OBSTACLE_CELL_SIZE - top.y) * slope
			row_end_x = clampf(row_end_x, minf(start.x, end.x), maxf(start.x, end.x))
		var left := floori(minf(row_start_x, row_end_x) / OBSTACLE_CELL_SIZE)
		var right := floori(maxf(row_start_x, row_end_x) / OBSTACLE_CELL_SIZE)
		row_start_x = row_end_x
		for x in range(left, right + 1):
			var cell := Vector2i(x, y)
			if not _obstacles_by_cell.has(cell):
				continue
			for obstacle: Rect2 in _obstacles_by_cell[cell]:
				if _segment_obstacles_checked.has(obstacle):
					continue
				_segment_obstacles_checked[obstacle] = true
				if segment_intersects_area(start, end, obstacle.grow(-EDGE_TOLERANCE)):
					return false
	return true


static func segment_intersects_area(start: Vector2, end: Vector2, area: Rect2) -> bool:
	var direction := end - start
	var enter := 0.0
	var leave := 1.0
	for axis in range(2):
		if direction[axis] == 0.0:
			if start[axis] < area.position[axis] or start[axis] > area.end[axis]:
				return false
			continue
		var first := (area.position[axis] - start[axis]) / direction[axis]
		var second := (area.end[axis] - start[axis]) / direction[axis]
		enter = maxf(enter, minf(first, second))
		leave = minf(leave, maxf(first, second))
		if enter > leave:
			return false
	return true


static func _rect_corners(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([
		rect.position, Vector2(rect.end.x, rect.position.y),
		rect.end, Vector2(rect.position.x, rect.end.y)
	])
