extends Node2D

signal details_changed
signal capacity_changed
signal fare_changed
signal ticket_sold(amount: int)

const Currency := preload("res://world/economy/currency.gd")
const SPEED := 860.0
const STOP_TIME := 1.0
const SEATS_PER_WAGON := 24
const SEAT_ROWS := 4
const EMPTY_SEAT_COLOR := Color("#657e92")
const OCCUPIED_SEAT_COLOR := Color.RED
const MAX_WAGONS := 4
const MAX_FARE := Currency.UNIT
const STOP_MAINTENANCE := Currency.UNIT
const WAGON_MAINTENANCE := 50
const CAR_HALF_SIZE := Vector2(17, 8)
const CAR_BODY := Rect2(-CAR_HALF_SIZE, CAR_HALF_SIZE * 2.0)
const HEADLIGHT_COLOR := Color("#fff1b5")
const CLEARANCE := 20.0
const TRACK_COLOR := Color("#526b80")
const SELECTED_LINE_COLOR := Color("#8de9ff")
const TRACK_WIDTH := 8.0
const TRACK_BED_WIDTH := 15.0
const TRACK_BED_COLOR := Color("#8e8982")
const RAIL_COLOR := Color("#3b4955")
const TRACK_CENTER_COLOR := Color("#aca7a0")
const TRIM_COLOR := Color("#e7f1f8")
const PLATFORM_COLOR := Color(0.12, 0.19, 0.26, 0.93)
const PLATFORM_WAITING_COLOR := Color(0.55, 0.16, 0.20, 0.93)
const GroundSurface := preload("res://world/ground_surface.gdshader")
const STOP_RADIUS := 11.0
const PLATFORM_BOUNDS := Rect2(-13, -7, 26, 14)
const PLATFORM_OFFSET := 16.0
const GlassTheme := preload("res://ui/glass_theme.tres")

class StopEvent:
	var stop: int
	var distance: float
	var arrival: float

class Train:
	var phase := 0.0
	var boarding_stop := -1
	var direction := 1
	var position := Vector2.ZERO
	var wagons: Array[Node2D] = []
	var passengers := 0

class Platform extends Node2D:
	var waiting: Dictionary[int, bool] = {}
	var count: Label

var length := 0.0
var line_number := 0
var fare := 0
var wagon_count := 1
var transported_yesterday := 0
var ticket_revenue_yesterday := 0
var _points := PackedVector2Array()
var _distances := PackedFloat32Array()
var _stop_indices := PackedInt32Array()
var _schedule: Array[StopEvent] = []
var _cycle_duration := 0.0
var _half_cycle := 0.0
var _time := 0.0
var _trains: Array[Train] = []
var _passengers: Dictionary[int, Train] = {}
var _transported_today: Dictionary[int, bool] = {}
var _departed_riders_today := 0
var _ticket_revenue_today := 0
var _platforms: Dictionary[Vector2i, Platform] = {}
var _selection: Line2D


func configure(points: PackedVector2Array, stop_indices: PackedInt32Array) -> void:
	_points = points
	_stop_indices = stop_indices
	_distances.append(0.0)
	for index in range(1, points.size()):
		length += points[index - 1].distance_to(points[index])
		_distances.append(length)
	_build_schedule()

	var local_points := PackedVector2Array()
	for point in points:
		local_points.append(to_local(point))
	var bed := Line2D.new()
	bed.points = local_points
	bed.width = TRACK_BED_WIDTH
	bed.default_color = TRACK_BED_COLOR
	var bed_material := ShaderMaterial.new()
	bed_material.shader = GroundSurface
	bed.material = bed_material
	bed.set_instance_shader_parameter(&"gravel", true)
	bed.joint_mode = Line2D.LINE_JOINT_ROUND
	bed.begin_cap_mode = Line2D.LINE_CAP_ROUND
	bed.end_cap_mode = Line2D.LINE_CAP_ROUND
	bed.antialiased = true
	# El pavimento cubre la base de la vía en los cruces.
	bed.z_index = -1
	add_child(bed)

	_add_track_layer(local_points, TRACK_WIDTH, RAIL_COLOR)
	_add_track_layer(local_points, TRACK_WIDTH - 3.0, TRACK_CENTER_COLOR)
	_selection = _add_track_layer(local_points, 4.0, SELECTED_LINE_COLOR)
	_selection.z_index = 1
	_selection.draw.connect(_draw_selected_stops)
	_selection.hide()

	for stop in stop_count():
		if stop > 0:
			_add_platform(stop, -1)
		if stop < stop_count() - 1:
			_add_platform(stop, 1)

	_add_train(0.0)
	_update_schedule()


func _add_platform(stop: int, direction: int) -> void:
	var index := _stop_indices[stop]
	var center := _points[index]
	var adjacent := _points[index + direction]
	var forward := (adjacent - center).normalized()
	var right := Vector2(-forward.y, forward.x)
	var platform := Platform.new()
	platform.position = to_local(center + right * PLATFORM_OFFSET)
	platform.rotation = forward.angle()
	platform.z_index = 2
	platform.draw.connect(_draw_platform.bind(platform))
	add_child(platform)
	_platforms[Vector2i(stop, direction)] = platform

	var label := Label.new()
	label.theme = GlassTheme
	label.rotation = -platform.rotation
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", TRIM_COLOR)
	platform.add_child(label)
	platform.count = label
	_update_platform_count(platform)


func set_selected(selected: bool) -> void:
	_selection.visible = selected


func _draw_selected_stops() -> void:
	for stop in stop_count():
		var center := _selection.to_local(stop_position(stop))
		_selection.draw_arc(center, STOP_RADIUS + 1.0, 0.0, TAU, 32, RAIL_COLOR, 4.0, true)
		_selection.draw_arc(center, STOP_RADIUS + 1.0, 0.0, TAU, 32, SELECTED_LINE_COLOR, 2.0, true)


func stop_position(stop: int) -> Vector2:
	return _points[_stop_indices[stop]]


func platform_distance_squared(point: Vector2, padding: float) -> float:
	var distance := INF
	for platform in _platforms.values():
		if PLATFORM_BOUNDS.grow(padding).has_point(platform.to_local(point)):
			distance = minf(distance, point.distance_squared_to(platform.global_position))
	return distance


func stop_count() -> int:
	return _stop_indices.size()


func car_position(passenger_id: int) -> Vector2:
	return _passengers[passenger_id].position


func train_count() -> int:
	return _trains.size()


func passenger_train_index(passenger_id: int) -> int:
	return _trains.find(_passengers[passenger_id])


func set_fare(amount: int) -> void:
	var previous := fare
	fare = clampi(amount, 0, MAX_FARE)
	if fare != previous:
		fare_changed.emit()
	details_changed.emit()


func set_wagon_count(count: int) -> void:
	var updated := clampi(count, 1, MAX_WAGONS)
	if updated == wagon_count:
		return
	for train in _trains:
		if train.passengers > updated * SEATS_PER_WAGON:
			return
	wagon_count = updated
	for train in _trains:
		_resize_wagons(train)
		_update_occupancy(train)
	_update_schedule()
	capacity_changed.emit()
	details_changed.emit()


func capacity() -> int:
	return train_count() * wagon_count * SEATS_PER_WAGON


func set_train_count(count: int) -> void:
	var target := clampi(count, 1, stop_count())
	var previous := train_count()
	while train_count() < target:
		_add_train(_next_train_phase())
	for index in range(train_count() - 1, -1, -1):
		if train_count() <= target:
			break
		var train := _trains[index]
		if train.passengers > 0:
			continue
		_trains.remove_at(index)
		for wagon in train.wagons:
			remove_child(wagon)
			wagon.queue_free()
	if train_count() != previous:
		_update_schedule()
		capacity_changed.emit()
	details_changed.emit()


func _next_train_phase() -> float:
	# Coloca el nuevo tranvía entre los dos más separados sin mover los que ya circulan.
	var phases: Array[float] = []
	for train in _trains:
		phases.append(train.phase)
	phases.sort()
	var phase := 0.0
	var widest := -1.0
	for index in phases.size():
		var end := phases[index + 1] if index + 1 < phases.size() else phases[0] + _cycle_duration
		var gap := end - phases[index]
		if gap > widest:
			widest = gap
			phase = phases[index] + gap / 2.0
	return fposmod(phase, _cycle_duration)


func _add_train(phase: float) -> void:
	var train := Train.new()
	train.phase = phase
	_trains.append(train)
	_resize_wagons(train)


func _resize_wagons(train: Train) -> void:
	while train.wagons.size() < wagon_count:
		var wagon := Node2D.new()
		wagon.z_index = 1
		wagon.draw.connect(_draw_wagon.bind(wagon, train, train.wagons.size()))
		add_child(wagon)
		train.wagons.append(wagon)
	while train.wagons.size() > wagon_count:
		var wagon: Node2D = train.wagons.pop_back()
		remove_child(wagon)
		wagon.queue_free()
	for wagon in train.wagons:
		wagon.queue_redraw()


func transported_today() -> int:
	return _transported_today.size() + _departed_riders_today


func absorb_service_totals(line: Node) -> void:
	_transported_today.merge(line._transported_today)
	_departed_riders_today += line._departed_riders_today
	transported_yesterday += line.transported_yesterday
	_ticket_revenue_today += line._ticket_revenue_today
	ticket_revenue_yesterday += line.ticket_revenue_yesterday


func close_day() -> void:
	transported_yesterday = transported_today()
	ticket_revenue_yesterday = _ticket_revenue_today
	_transported_today.clear()
	_departed_riders_today = 0
	_ticket_revenue_today = 0
	details_changed.emit()


func maintenance_cost(stop_price := STOP_MAINTENANCE, wagon_price := WAGON_MAINTENANCE) -> int:
	return stop_count() * stop_price + train_count() * wagon_count * wagon_price


func travel_time(from_stop: int, to_stop: int) -> float:
	var distance := absf(_stop_distance(to_stop) - _stop_distance(from_stop))
	var intermediate_stops := maxi(0, absi(to_stop - from_stop) - 1)
	return distance / SPEED + intermediate_stops * STOP_TIME


func is_boarding(stop: int, passenger_id: int) -> bool:
	return _passengers[passenger_id].boarding_stop == stop


func add_waiting_passenger(stop: int, destination: int, passenger_id: int) -> void:
	var platform := _platforms[Vector2i(stop, signi(destination - stop))]
	platform.waiting[passenger_id] = true
	_update_platform_count(platform)


func remove_waiting_passenger(stop: int, destination: int, passenger_id: int) -> void:
	var platform := _platforms[Vector2i(stop, signi(destination - stop))]
	if platform.waiting.erase(passenger_id):
		_update_platform_count(platform)


func _update_platform_count(platform: Platform) -> void:
	var label := platform.count
	platform.queue_redraw()
	label.visible = not platform.waiting.is_empty()
	if not label.visible:
		return
	label.text = str(platform.waiting.size())
	label.add_theme_font_size_override("font_size", mini(10, floori(30.0 / label.text.length())))
	label.reset_size()
	label.pivot_offset = label.size / 2.0
	label.position = -label.pivot_offset


func try_board(from_stop: int, to_stop: int, passenger_id: int, balance: int, prepaid := false) -> bool:
	var direction := 1 if to_stop > from_stop else -1
	if (not prepaid and fare > maxi(0, balance)) or _passengers.has(passenger_id):
		return false
	for train in _trains:
		if train.boarding_stop != from_stop or train.direction != direction or train.passengers >= wagon_count * SEATS_PER_WAGON:
			continue
		_add_passenger(train, passenger_id)
		_transported_today[passenger_id] = true
		if not prepaid and fare > 0:
			_ticket_revenue_today += fare
			ticket_sold.emit(fare)
		details_changed.emit()
		return true
	return false


func restore_passenger(passenger_id: int, train_index: int) -> void:
	var train := _trains[train_index]
	if train.passengers == wagon_count * SEATS_PER_WAGON:
		# Las partidas anteriores podían retirar vagones con pasajeros a bordo.
		set_wagon_count(wagon_count + 1)
	_add_passenger(train, passenger_id)


func _add_passenger(train: Train, passenger_id: int) -> void:
	_passengers[passenger_id] = train
	train.passengers += 1
	_update_occupancy(train)


func alight(passenger_id: int) -> void:
	var train: Train = _passengers.get(passenger_id)
	if train != null:
		_passengers.erase(passenger_id)
		train.passengers -= 1
		_update_occupancy(train)


func _update_occupancy(train: Train) -> void:
	for wagon in train.wagons:
		wagon.queue_redraw()


func _stop_distance(stop: int) -> float:
	return _distances[_stop_indices[stop]]


func _stop_arrival(stop: int, direction: int) -> float:
	var distance := _stop_distance(stop)
	if direction > 0:
		return distance / SPEED + stop * STOP_TIME
	return _half_cycle + (length - distance) / SPEED + (stop_count() - 1 - stop) * STOP_TIME


func _build_schedule() -> void:
	_half_cycle = length / SPEED + (stop_count() - 1) * STOP_TIME
	_cycle_duration = 2.0 * _half_cycle
	for stop in range(stop_count() - 1):
		_add_stop_event(stop, 1)
	for stop in range(stop_count() - 1, 0, -1):
		_add_stop_event(stop, -1)


func _add_stop_event(stop: int, direction: int) -> void:
	var entry := StopEvent.new()
	entry.stop = stop
	entry.distance = _stop_distance(stop)
	entry.arrival = _stop_arrival(stop, direction)
	_schedule.append(entry)


func segments() -> PackedVector2Array:
	return _points


func distance_to_track(point: Vector2) -> float:
	for train in _trains:
		for wagon in train.wagons:
			if CAR_BODY.has_point(wagon.to_local(point)):
				return 0.0
	var distance := INF
	for index in range(1, _points.size()):
		var closest := Geometry2D.get_closest_point_to_segment(point, _points[index - 1], _points[index])
		distance = minf(distance, point.distance_to(closest))
	return distance


func _physics_process(delta: float) -> void:
	_time = fposmod(_time + delta, _cycle_duration)
	_update_schedule()


func _update_schedule() -> void:
	for train in _trains:
		_update_train(train, fposmod(_time + train.phase, _cycle_duration))


func _update_train(train: Train, time: float) -> void:
	var low := 0
	var high := _schedule.size()
	while low + 1 < high:
		var middle := (low + high) >> 1
		if _schedule[middle].arrival <= time:
			low = middle
		else:
			high = middle
	var current := _schedule[low]
	var next := _schedule[(low + 1) % _schedule.size()]
	train.direction = 1 if next.stop > current.stop else -1
	var elapsed := time - current.arrival
	train.boarding_stop = current.stop if elapsed < STOP_TIME else -1
	var travelled := maxf(0.0, elapsed - STOP_TIME) * SPEED
	_update_car(train, move_toward(current.distance, next.distance, travelled))


func _update_car(train: Train, distance: float) -> void:
	train.position = _track_transform(distance).origin
	var spacing := minf(38.0, length / wagon_count)
	var span := spacing * (wagon_count - 1)
	var first := clampf(distance - span / 2.0, 0.0, length - span)
	for index in wagon_count:
		var offset := wagon_count - 1 - index if train.direction > 0 else index
		var wagon := train.wagons[index]
		wagon.global_transform = _track_transform(first + offset * spacing)
		if train.direction < 0:
			wagon.rotate(PI)
		if wagon_count > 1:
			wagon.scale = Vector2(minf(1.0, spacing / 38.0), maxf(0.5, minf(1.0, spacing / 20.0)))


func _track_transform(distance: float) -> Transform2D:
	var index := clampi(_distances.bsearch(distance), 1, _points.size() - 1)
	var start := _points[index - 1]
	var finish := _points[index]
	var position_on_segment := clampf(inverse_lerp(_distances[index - 1], _distances[index], distance), 0.0, 1.0)
	var angle := (finish - start).angle()
	return Transform2D(angle, start.lerp(finish, position_on_segment))


func _add_track_layer(points: PackedVector2Array, width: float, color: Color) -> Line2D:
	var layer := Line2D.new()
	layer.points = points
	layer.width = width
	layer.default_color = color
	layer.joint_mode = Line2D.LINE_JOINT_ROUND
	layer.begin_cap_mode = Line2D.LINE_CAP_ROUND
	layer.end_cap_mode = Line2D.LINE_CAP_ROUND
	layer.antialiased = true
	add_child(layer)
	return layer


func _draw_platform(platform: Platform) -> void:
	_draw_rounded_surface(platform, PLATFORM_BOUNDS, 2, TRIM_COLOR)
	var color := PLATFORM_COLOR if platform.waiting.is_empty() else PLATFORM_WAITING_COLOR
	_draw_rounded_surface(platform, PLATFORM_BOUNDS.grow(-1.0), 2, color)
	_draw_rounded_surface(platform, Rect2(-11, 3, 22, 6), 2, Color("#243d52"))
	_draw_rounded_surface(platform, Rect2(-10, 4, 20, 3), 1, Color("#7799ad"))
	platform.draw_line(Vector2(-9, 4), Vector2(9, 4), Color("#b5d2df"), 1.0, true)
	for passenger in mini(platform.waiting.size(), 5):
		var center := Vector2(-9.0 + passenger * 4.5, -8.5)
		platform.draw_circle(center + Vector2(0, 1.0), 2.0, RAIL_COLOR, true, -1.0, true)
		platform.draw_circle(center, 1.35, TRIM_COLOR, true, -1.0, true)


func _draw_wagon(wagon: Node2D, train: Train, wagon_index: int) -> void:
	if wagon_index == 0:
		_draw_headlight_beam(wagon, -1.0)
		_draw_headlight_beam(wagon, 1.0)
	var paint := Color("#b5cbd9") if wagon_index == 0 else Color("#9db5c5")
	_draw_rounded_surface(wagon, CAR_BODY.grow(0.5), 6, Color("#304557"))
	_draw_rounded_surface(wagon, CAR_BODY.grow(-1.0), 5, paint)
	_draw_rounded_surface(wagon, Rect2(-13, -6.5, 26, 13), 4, Color("#263b4e"))
	var occupied := clampi(train.passengers - wagon_index * SEATS_PER_WAGON, 0, SEATS_PER_WAGON)
	for seat in SEATS_PER_WAGON:
		@warning_ignore("integer_division")
		var column := seat / SEAT_ROWS
		var row := seat % SEAT_ROWS
		var center := Vector2(10.0 - column * 4.0, (row - 1.5) * 2.5)
		center.y += -0.5 if row < SEAT_ROWS / 2.0 else 0.5
		var color := OCCUPIED_SEAT_COLOR if seat < occupied else EMPTY_SEAT_COLOR
		wagon.draw_circle(center, 1.1, color, true, -1.0, true)
	for side in [-3.5, 3.5]:
		if wagon_index == 0:
			var headlight := Vector2(14.5, side)
			wagon.draw_circle(headlight, 3.4, Color(1.0, 0.9, 0.57, 0.22), true, -1.0, true)
			wagon.draw_circle(headlight, 1.6, HEADLIGHT_COLOR, true, -1.0, true)
		if wagon_index == train.wagons.size() - 1:
			wagon.draw_circle(Vector2(-14.5, side), 1.6, Color("#ff737f"), true, -1.0, true)


func _draw_headlight_beam(wagon: Node2D, side: float) -> void:
	var source := Vector2(16.0, side * 3.5)
	var end := Vector2(49.0, side * 7.0)
	var core := Color(HEADLIGHT_COLOR, 0.72)
	var faded := Color(HEADLIGHT_COLOR, 0.0)
	for edge in [-1.0, 1.0]:
		wagon.draw_polygon(
			PackedVector2Array([source, end, end + Vector2(0, edge * 6.0), source + Vector2(0, edge)]),
			PackedColorArray([core, faded, faded, faded])
		)


func _draw_rounded_surface(item: CanvasItem, area: Rect2, radius: int, color: Color) -> void:
	var surface := StyleBoxFlat.new()
	surface.bg_color = color
	surface.set_corner_radius_all(radius)
	item.draw_style_box(surface, area)

func save_state(resident_keys: Dictionary) -> Dictionary:
	var riders: Array[String] = []
	var past_riders := _departed_riders_today
	for rider in _transported_today:
		if resident_keys.has(rider):
			riders.append(resident_keys[rider])
		else:
			past_riders += 1
	var phases: Array[float] = []
	for train in _trains:
		phases.append(train.phase)
	return {
		"number": line_number, "fare": fare, "wagons": wagon_count,
		"stops": Array(_stop_indices),
		"train_phases": phases,
		"time": _time, "riders": riders, "past_riders": past_riders,
		"yesterday_riders": transported_yesterday, "today_revenue": _ticket_revenue_today,
		"yesterday_revenue": ticket_revenue_yesterday,
	}


func restore_state(state: Dictionary, residents: Dictionary) -> void:
	set_fare(int(state.fare))
	set_wagon_count(int(state.wagons))
	var phases: Array = state.get("train_phases", [0.0])
	_trains[0].phase = fposmod(float(phases[0]), _cycle_duration)
	for index in range(1, phases.size()):
		_add_train(fposmod(float(phases[index]), _cycle_duration))
	_time = fposmod(float(state.time), _cycle_duration)
	_departed_riders_today = int(state.past_riders)
	for key in state.riders:
		var resident: Node = residents[key]
		_transported_today[resident.get_instance_id()] = true
	transported_yesterday = int(state.yesterday_riders)
	_ticket_revenue_today = int(state.today_revenue)
	ticket_revenue_yesterday = int(state.yesterday_revenue)
	_update_schedule()
