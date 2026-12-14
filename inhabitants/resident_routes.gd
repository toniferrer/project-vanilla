extends RefCounted

const ServiceQueue := preload("res://buildings/service_queue.gd")
const TramLine := preload("res://world/transport/tram_line.gd")
const PedestrianStreet := preload("res://world/transport/pedestrian_street.gd")
const EDGE_TOLERANCE := 0.001
const OBSTACLE_CELL_SIZE := 96.0
const STREET_CELL_SIZE := 96.0
const ACCESS_OFFSET := Vector2(28.0, 0.0)
const PARKING_OFFSET := Vector2(32.0, 0.0)
const ACCESS_AREA := Rect2(24, -10, 12, 20)
const WORK_COLOR := Color(0, 0.65, 0.2)
const FOOD_COLOR := Color(0.1, 0.35, 1)

enum ServicePurpose { WORK, SHOPPING }
const WALK_SPEED := 85.0
const STREET_SPEED := WALK_SPEED * PedestrianStreet.SPEED_MULTIPLIER

const MAX_PREFERENCE := 50
const START_ID := 0
const ARRIVAL_ID := 1
const ROUTE_BUDGET_USEC := 3000
const MAX_REQUESTS_PER_FRAME := 8
const MAX_PATH_WORKERS := 4
const TRAIL_CELL_SIZE := 128.0
const MIN_TRAIL_LENGTH := 48.0
const TRAILS_PER_CELL := 4
const MAX_TRAIL_DETOUR := 1.10

class TransportPreferences:
	var walking: int
	var tram: int

	func _init(walking_preference: int, tram_preference: int) -> void:
		walking = clampi(walking_preference, 1, MAX_PREFERENCE)
		tram = clampi(tram_preference, 1, MAX_PREFERENCE)

class Visit:
	var building: Polygon2D
	var points := PackedVector2Array()
	var service: ServiceQueue
	var tram: TramLine
	var boarding_stop := 0
	var alighting_stop := 0
	var after_tram := PackedVector2Array()
	var travel_time := INF

class TramAccess:
	var evaluated := false
	var line: TramLine
	var stop := -1
	var path := PackedVector2Array()
	var duration := INF

class WalkingPath:
	var points: PackedVector2Array
	var geometry_revision := -1
	var duration := -1.0
	var trail_day := -1
	var uses_shared_trail := false

class RouteRequest:
	signal resumed
	var resident_id: int
	var revision: int
	var fare_revision: int
	var cancelled := false
	var path_result := PackedVector2Array()

class PathWorker:
	var solver: RefCounted
	var geometry_revision := -1
	var task_id := -1
	var request: RouteRequest
	var points := PackedVector2Array()

	func solve(start: Vector2, end: Vector2) -> void:
		points = solver._find_obstacle_path(start, end)

class ServiceCandidate:
	var building: Polygon2D
	var service: ServiceQueue
	var lower_bound: float
	var order: int

var bounds: Rect2:
	set(area):
		if area != bounds:
			bounds = area
			_invalidate_walking_paths()
var revision := 0
var _clearance: float
var _buildings: Array[Polygon2D] = []
var _closed_buildings: Dictionary[Polygon2D, bool] = {}
var _obstacles: Array[Rect2] = []
var _obstacles_by_cell: Dictionary[Vector2i, Array] = {}
var _tram_lines: Array[TramLine] = []
var _fixed_points: Dictionary[Vector2, int] = {}
var _walking_paths: Dictionary[Vector2, Dictionary] = {}
var _used_trails: Dictionary[Vector2i, Array] = {}
var _trail_day := 0
var _route_requests: Dictionary[int, Callable] = {}
var _suspended_requests: Dictionary[int, RouteRequest] = {}
var _route_deadline := 0
var _fare_revision := 0
var _graph := AStar2D.new()
var _streets: Array[PedestrianStreet] = []
var _street_segments: Array[PackedVector2Array] = []
var _street_segments_by_cell: Dictionary[Vector2i, Array] = {}
var _graph_dirty := true
var _geometry_revision := 0
var _path_workers: Array[PathWorker] = []


func _init(radius: float, padding := 0.1) -> void:
	_clearance = radius + padding


func queue_route_request(resident_id: int, callback: Callable) -> void:
	if not _route_requests.has(resident_id) and not _suspended_requests.has(resident_id):
		_route_requests[resident_id] = _start_route_request.bind(resident_id, callback)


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
	_route_requests[request.resident_id] = _resume_route_request.bind(request)
	await request.resumed


func _resume_route_request(request: RouteRequest) -> void:
	_suspended_requests.erase(request.resident_id)
	request.resumed.emit()


func process_route_requests() -> void:
	_route_deadline = Time.get_ticks_usec() + ROUTE_BUDGET_USEC
	_collect_path_tasks()
	if _route_requests.is_empty():
		return
	var processed := 0
	# Las claves mantienen el orden de llegada. Cada habitante tiene como máximo una solicitud.
	for resident_id: int in _route_requests.keys():
		if processed >= MAX_REQUESTS_PER_FRAME or (processed > 0 and Time.get_ticks_usec() >= _route_deadline):
			break
		var callback: Callable = _route_requests.get(resident_id, Callable())
		_route_requests.erase(resident_id)
		if callback.is_valid():
			callback.call()
			processed += 1


func _collect_path_tasks() -> void:
	for worker in _path_workers:
		if worker.task_id < 0 or not WorkerThreadPool.is_task_completed(worker.task_id):
			continue
		WorkerThreadPool.wait_for_task_completion(worker.task_id)
		worker.task_id = -1
		var request := worker.request
		var resident_id := request.resident_id
		worker.request = null
		if _suspended_requests.get(resident_id) == request:
			request.path_result = worker.points
			_route_requests[resident_id] = _resume_route_request.bind(request)


func finish_path_tasks() -> void:
	for worker in _path_workers:
		if worker.task_id >= 0:
			WorkerThreadPool.wait_for_task_completion(worker.task_id)
	_path_workers.clear()


func _available_path_worker() -> PathWorker:
	for worker in _path_workers:
		if worker.task_id < 0:
			return worker
	if _path_workers.size() == MAX_PATH_WORKERS:
		return null
	var worker := PathWorker.new()
	worker.solver = get_script().new(0.0)
	_path_workers.append(worker)
	return worker


func _find_threaded_path(start: Vector2, end: Vector2, request: RouteRequest) -> PackedVector2Array:
	var worker := _available_path_worker()
	while worker == null and request_is_current(request):
		await _yield_route_request(request)
		worker = _available_path_worker()
	if not request_is_current(request):
		return PackedVector2Array()
	if worker.geometry_revision != _geometry_revision:
		# Cada hilo tiene su propio AStar y una copia de la geometría, sin nodos de la escena.
		worker.solver.bounds = bounds
		worker.solver._obstacles = _obstacles.duplicate()
		worker.solver._obstacles_by_cell = _obstacles_by_cell.duplicate(true)
		worker.solver._graph_dirty = true
		worker.geometry_revision = _geometry_revision
	worker.request = request
	_suspended_requests[request.resident_id] = request
	worker.task_id = WorkerThreadPool.add_task(worker.solve.bind(start, end))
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
	var obstacle := clearance_rect(footprint)
	_obstacles.append(obstacle)
	_update_obstacle_cells(obstacle, true)
	if entrance_open:
		_register_fixed_point(access_point(building))
	else:
		_closed_buildings[building] = true
	_invalidate_walking_paths()


func remove_building(building: Polygon2D) -> void:
	var index := _buildings.find(building)
	if index == -1:
		return
	_buildings.remove_at(index)
	_update_obstacle_cells(_obstacles[index], false)
	_obstacles.remove_at(index)
	_invalidate_walking_paths()
	if not _closed_buildings.erase(building):
		_unregister_fixed_point(access_point(building))


func close_building_entrance(building: Polygon2D) -> void:
	_closed_buildings[building] = true
	_unregister_fixed_point(access_point(building))
	_invalidate_walking_paths()


func add_tram_line(line: TramLine) -> void:
	_tram_lines.append(line)
	line.fare_changed.connect(_on_tram_fare_changed)
	for stop in line.stop_count():
		_register_fixed_point(line.stop_position(stop))
	revision += 1


func remove_tram_line(line: TramLine) -> void:
	if not _tram_lines.has(line):
		return
	_tram_lines.erase(line)
	line.fare_changed.disconnect(_on_tram_fare_changed)
	for stop in line.stop_count():
		_unregister_fixed_point(line.stop_position(stop))
	revision += 1


func _on_tram_fare_changed() -> void:
	_fare_revision += 1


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


func _invalidate_walking_paths() -> void:
	# Las rutas almacenadas se comprueban al volver a usarlas.
	_graph_dirty = true
	_geometry_revision += 1
	revision += 1


func walking_route_is_passable(start: Vector2, points: PackedVector2Array, next_point: int = 0) -> bool:
	if not is_walkable(start):
		return false
	for index in range(next_point, points.size()):
		var point := points[index]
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
	_walking_paths.erase(point)
	for destinations: Dictionary in _walking_paths.values():
		destinations.erase(point)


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
	for obstacle in _obstacles:
		if obstacle.grow(-EDGE_TOLERANCE).has_point(point):
			return false
	return true


func find_random_visit(start: Vector2, color: Color, home: Polygon2D, preferences: TransportPreferences = null, fare_budget := 0, request: RouteRequest = null) -> Visit:
	var candidates: Array[Polygon2D] = []
	for building in _buildings:
		if building != home and building.color.is_equal_approx(color):
			candidates.append(building)
	candidates.shuffle()
	var boarding := TramAccess.new()
	for building in candidates:
		var visit: Array[Visit] = await _evaluate_round_trip(start, building, home, preferences, fare_budget, boarding, request)
		if not visit.is_empty():
			return visit[0]
		if not request_is_current(request):
			return null
	return null


func reserve_service_visit(
	start: Vector2,
	purpose: ServicePurpose,
	home: Polygon2D,
	preferences: TransportPreferences,
	fare_budget: int,
	request: RouteRequest,
	current_workplace: Polygon2D = null,
	current_travel_time := INF,
) -> Visit:
	var candidates: Array[ServiceCandidate] = []
	var fastest := WALK_SPEED
	for tram in _tram_lines:
		if tram.fare <= fare_budget and tram.stop_count() >= 2:
			fastest = maxf(fastest, TramLine.SPEED)
			break
	var home_access := access_point(home)
	for building in _buildings:
		if building == current_workplace or _closed_buildings.has(building):
			continue
		var service: ServiceQueue
		if purpose == ServicePurpose.WORK:
			service = building.employment_service()
		elif building.color.is_equal_approx(FOOD_COLOR) and int(building.get("inventory")) > 0:
			service = building.get("service") as ServiceQueue
		if service == null or not service.has_available_place() \
				or (purpose == ServicePurpose.WORK and not service.has_job_opening()):
			continue
		var candidate := ServiceCandidate.new()
		candidate.building = building
		candidate.service = service
		candidate.order = candidates.size()
		var access := access_point(building)
		candidate.lower_bound = (start.distance_to(access) + access.distance_to(home_access)) / fastest
		candidates.append(candidate)
	candidates.sort_custom(_service_candidate_before)

	var best: Visit
	var best_distance := current_travel_time
	var best_order := 0
	var boarding := TramAccess.new()
	for candidate in candidates:
		var cannot_improve := candidate.lower_bound > best_distance + 0.001
		if cannot_improve:
			break
		var trip: Array[Visit] = await _evaluate_round_trip(start, candidate.building, home, preferences, fare_budget, boarding, request)
		if not request_is_current(request):
			return null
		if trip.is_empty() or not candidate.service.has_available_place() \
				or (purpose == ServicePurpose.SHOPPING and int(candidate.building.get("inventory")) == 0) \
				or (purpose == ServicePurpose.WORK and not candidate.service.has_job_opening()):
			continue
		var outbound: Visit = trip[0]
		var inbound: Visit = trip[1]
		var distance := outbound.travel_time + inbound.travel_time
		if distance < best_distance or (best != null and distance == best_distance and candidate.order < best_order):
			best_distance = distance
			best_order = candidate.order
			outbound.service = candidate.service
			best = outbound
	if request_is_current(request) and best != null \
			and (purpose != ServicePurpose.WORK or best.service.has_job_opening()) \
			and (purpose != ServicePurpose.SHOPPING or int(best.building.get("inventory")) > 0) \
			and best.service.try_reserve(request.resident_id):
		return best
	return null


func reserve_workplace_visit(start: Vector2, workplace: Polygon2D, home: Polygon2D, preferences: TransportPreferences, fare_budget: int, request: RouteRequest, review_job: bool) -> Visit:
	var service: ServiceQueue = workplace.employment_service()
	var boarding := TramAccess.new()
	var trip := await _evaluate_round_trip(start, workplace, home, preferences, fare_budget, boarding, request)
	if review_job and request_is_current(request):
		var travel_time: float = INF if trip.is_empty() else trip[0].travel_time + trip[1].travel_time
		var alternative := await reserve_service_visit(start, ServicePurpose.WORK, home, preferences, fare_budget, request, workplace, travel_time)
		if alternative != null:
			return alternative
	if trip.is_empty() or not request_is_current(request) or not service.try_reserve(request.resident_id):
		return null
	var visit := trip[0]
	visit.service = service
	return visit


func _service_candidate_before(a: ServiceCandidate, b: ServiceCandidate) -> bool:
	if a.lower_bound != b.lower_bound:
		return a.lower_bound < b.lower_bound
	return a.order < b.order


func _walking_time(start: Vector2, points: PackedVector2Array) -> float:
	var end := points[-1]
	if _fixed_points.has(start) and _fixed_points.has(end):
		var reverse := _reverse_path(start, end)
		var first := end if reverse else start
		var last := start if reverse else end
		var cached: WalkingPath = _walking_paths[first][last]
		if cached.duration < 0.0:
			cached.duration = _measure_walking_time(first, cached.points)
		return cached.duration
	return _measure_walking_time(start, points)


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
	if not _buildings.has(building) or _closed_buildings.has(building):
		return null
	var entrance := access_point(building)
	var visit := Visit.new()
	visit.building = building
	var walking := await _find_path(start, entrance, request)
	if not request_is_current(request):
		return null
	if not walking.is_empty():
		visit.points = walking.slice(1)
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
			if boarding.duration + ride + arrival.distance_to(entrance) / WALK_SPEED + tram_penalty >= best_score:
				continue
			var exit_path := await _find_path(arrival, entrance, request)
			if not request_is_current(request):
				return null
			if exit_path.is_empty():
				continue
			var total := boarding.duration + ride + _walking_time(arrival, exit_path)
			var score := total + tram_penalty
			if score < best_score:
				best_score = score
				visit.travel_time = total
				visit.points = boarding.path.slice(1)
				visit.tram = closest_tram
				visit.boarding_stop = boarding.stop
				visit.alighting_stop = alighting_stop
				visit.after_tram = exit_path.slice(1)
	return visit if visit.travel_time < INF else null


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
	return calculate.call(start, end, null)


func find_requested_path(start: Vector2, end: Vector2, request: RouteRequest) -> PackedVector2Array:
	return await _find_path(start, end, request)


func _find_path(start: Vector2, end: Vector2, request: RouteRequest) -> PackedVector2Array:
	if not _fixed_points.has(start) or not _fixed_points.has(end):
		return await _find_uncached_path(start, end, true, request)

	# Guarda una única ruta para la ida y la vuelta, incluso si no hay conexión.
	var reverse := _reverse_path(start, end)
	var first := end if reverse else start
	var last := start if reverse else end
	if not _walking_paths.has(first):
		_walking_paths[first] = {}
	var destinations := _walking_paths[first]
	var previous: WalkingPath = destinations.get(last)
	if previous != null and previous.geometry_revision != _geometry_revision:
		if previous.points.is_empty() or not walking_route_is_passable(first, previous.points):
			destinations.erase(last)
		else:
			previous.geometry_revision = _geometry_revision
	if not destinations.has(last):
		var entry := WalkingPath.new()
		entry.points = _try_walked_trail(first, last)
		entry.uses_shared_trail = not entry.points.is_empty()
		if not entry.uses_shared_trail:
			entry.points = await _find_uncached_path(first, last, false, request)
			if not request_is_current(request):
				return PackedVector2Array()
		if not destinations.has(last):
			entry.geometry_revision = _geometry_revision
			entry.trail_day = _trail_day
			destinations[last] = entry
	var cached: WalkingPath = destinations[last]
	if not cached.uses_shared_trail and not cached.points.is_empty() and not _used_trails.is_empty() and cached.trail_day != _trail_day:
		cached.trail_day = _trail_day
		if cached.duration < 0.0:
			cached.duration = _measure_walking_time(first, cached.points)
		var shared := _find_shared_path(first, last, cached.duration)
		if not shared.is_empty():
			cached.points = shared
			cached.duration = -1.0
			cached.uses_shared_trail = true
	var result := cached.points.duplicate()
	if reverse:
		result.reverse()
	return result


func _try_walked_trail(start: Vector2, end: Vector2) -> PackedVector2Array:
	if _used_trails.is_empty() or not bounds.has_point(start) or not bounds.has_point(end):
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
		return await _find_threaded_path(start, end, request)
	return _find_obstacle_path(start, end)


func _find_obstacle_path(start: Vector2, end: Vector2) -> PackedVector2Array:
	if _graph_dirty:
		_rebuild_graph()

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


func _rebuild_graph() -> void:
	_graph.clear()
	var points: Dictionary[Vector2, bool] = {}
	for rect in _obstacles:
		for corner in _rect_corners(rect):
			points[corner] = true
	var next_id := 2
	for point in points:
		if not is_walkable(point):
			continue
		_graph.add_point(next_id, point)
		for id in range(2, next_id):
			if _segment_is_clear(point, _graph.get_point_position(id)):
				_graph.connect_points(id, next_id)
		next_id += 1

	_graph_dirty = false


func _obstacle_cell(point: Vector2) -> Vector2i:
	return Vector2i((point / OBSTACLE_CELL_SIZE).floor())


func _update_obstacle_cells(obstacle: Rect2, adding: bool) -> void:
	var interior := obstacle.grow(-EDGE_TOLERANCE)
	var bounds_rect := interior.abs()
	var first := _obstacle_cell(bounds_rect.position)
	var last := _obstacle_cell(bounds_rect.end)
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var cell := Vector2i(x, y)
			if adding:
				if not _obstacles_by_cell.has(cell):
					_obstacles_by_cell[cell] = []
				_obstacles_by_cell[cell].append(interior)
			else:
				var obstacles: Array = _obstacles_by_cell[cell]
				obstacles.erase(interior)
				if obstacles.is_empty():
					_obstacles_by_cell.erase(cell)


func _segment_is_clear(start: Vector2, end: Vector2) -> bool:
	var first := _obstacle_cell(start.min(end))
	var last := _obstacle_cell(start.max(end))
	var cell_count := (last.x - first.x + 1) * (last.y - first.y + 1)
	# Long diagonals can enclose more cells than there are obstacles.
	if cell_count >= _obstacles.size():
		for obstacle in _obstacles:
			if segment_intersects_area(start, end, obstacle.grow(-EDGE_TOLERANCE)):
				return false
		return true

	var checked: Dictionary[Rect2, bool] = {}
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var cell := Vector2i(x, y)
			if not _obstacles_by_cell.has(cell):
				continue
			for interior: Rect2 in _obstacles_by_cell[cell]:
				if checked.has(interior):
					continue
				checked[interior] = true
				if segment_intersects_area(start, end, interior):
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
